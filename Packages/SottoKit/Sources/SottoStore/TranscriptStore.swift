import Foundation
import GRDB
import SottoTranscript

/// The transcript library, in SQLite.
public struct TranscriptStore: Sendable {
    private let database: any DatabaseWriter

    /// `$SOTTO_DB` if set, otherwise `~/Library/Application Support/Sotto/sotto.db`.
    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let path = environment["SOTTO_DB"], !path.isEmpty { return (path as NSString).expandingTildeInPath }
        return URL.applicationSupportDirectory.appending(path: "Sotto/sotto.db").path(percentEncoded: false)
    }

    public init(path: String) throws {
        try FileManager.default.createDirectory(
            at: URL(filePath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
        database = try DatabasePool(path: path)
        try Self.migrator.migrate(database)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "transcript") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("title", .text).notNull()
                t.column("source", .text).notNull()
                t.column("status", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("duration", .double)
                t.column("error", .text)
                t.column("audioPath", .text).notNull()
                t.column("microphonePath", .text)
                t.column("playbackPath", .text)
            }
            try db.create(table: "speaker") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("transcript", onDelete: .cascade).notNull()
                t.column("name", .text).notNull()
            }
            try db.create(table: "segment") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("transcript", onDelete: .cascade).notNull()
                t.belongsTo("speaker", onDelete: .setNull)
                t.column("start", .double).notNull()
                t.column("words", .text).notNull()
                t.column("text", .text).notNull()
            }
            try db.create(virtualTable: "segment_ft", using: FTS5()) { t in
                t.synchronize(withTable: "segment")
                t.tokenizer = .unicode61()
                t.column("text")
            }
            try db.create(table: "aIOutput") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("transcript", onDelete: .cascade).notNull()
                t.column("prompt", .text).notNull()
                t.column("model", .text).notNull()
                t.column("text", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }
        }
        return migrator
    }

    // MARK: - Reading

    /// Transcripts matching `search` in their title or text, newest first. Yields again after every change.
    public func transcripts(matching search: String = "") -> AsyncValueObservation<[Transcript]> {
        ValueObservation.tracking { try Self.fetchTranscripts($0, matching: search) }.removeDuplicates().values(in: database)
    }

    public func fetchTranscripts(matching search: String = "") throws -> [Transcript] {
        try database.read { try Self.fetchTranscripts($0, matching: search) }
    }

    private static func fetchTranscripts(_ db: Database, matching search: String) throws -> [Transcript] {
        guard !search.allSatisfy(\.isWhitespace) else {
            return try Transcript.order(Column("createdAt").desc, Column("id").desc).fetchAll(db)
        }
        let title = "%" + search.replacing(#/[\\%_]/#) { "\\" + $0.output } + "%"
        var filter = "title LIKE :title ESCAPE '\\'"
        var arguments: StatementArguments = ["title": title]
        // Nil when there is nothing but punctuation.
        if let pattern = FTS5Pattern(matchingAllPrefixesIn: search) {
            filter += """
                 OR id IN (
                    SELECT segment.transcriptId FROM segment JOIN segment_ft ON segment_ft.rowid = segment.id
                    WHERE segment_ft MATCH :pattern)
                """
            arguments += ["pattern": pattern]
        }
        return try Transcript.fetchAll(
            db, sql: "SELECT * FROM transcript WHERE \(filter) ORDER BY createdAt DESC, id DESC", arguments: arguments)
    }

    public func detail(of id: Int64) -> AsyncValueObservation<TranscriptDetail?> {
        ValueObservation.tracking { try Self.fetchDetail($0, id: id) }.removeDuplicates().values(in: database)
    }

    public func fetchDetail(of id: Int64) throws -> TranscriptDetail? {
        try database.read { try Self.fetchDetail($0, id: id) }
    }

    private static func fetchDetail(_ db: Database, id: Int64) throws -> TranscriptDetail? {
        guard let transcript = try Transcript.fetchOne(db, key: id) else { return nil }
        let mine = Column("transcriptId") == id
        return TranscriptDetail(
            transcript: transcript,
            speakers: try Speaker.filter(mine).order(Column("id")).fetchAll(db),
            segments: try StoredSegment.filter(mine).order(Column("start"), Column("id")).fetchAll(db),
            outputs: try AIOutput.filter(mine).order(Column("createdAt").desc, Column("id").desc).fetchAll(db))
    }

    // MARK: - Transcribing

    @discardableResult
    public func add(_ transcript: Transcript) throws -> Transcript {
        try database.write { try transcript.inserted($0) }
    }

    /// Takes the oldest queued transcript and marks it as being transcribed.
    public func startNext() throws -> Transcript? {
        try database.write { db in
            guard var next = try Transcript.filter(Column("status") == Transcript.Status.queued.rawValue)
                .order(Column("id")).fetchOne(db)
            else { return nil }
            next.status = .transcribing
            next.error = nil
            try next.update(db)
            return next
        }
    }

    /// Saves the result, replacing any earlier one.
    public func finish(_ id: Int64, duration: Double, segments: [Segment]) throws {
        try update(id) { db, transcript in
            transcript.status = .done
            transcript.duration = duration
            transcript.error = nil
            try StoredSegment.filter(Column("transcriptId") == id).deleteAll(db)
            try Speaker.filter(Column("transcriptId") == id).deleteAll(db)

            var speakerIds: [String: Int64] = [:]
            for segment in segments {
                if let label = segment.speaker, speakerIds[label] == nil {
                    let others = speakerIds.keys.count { $0 != MeetingMerger.me }
                    let name = label == MeetingMerger.me ? label : "Speaker \(others + 1)"
                    speakerIds[label] = try Speaker(transcriptId: id, name: name).inserted(db).id
                }
                _ = try StoredSegment(
                    transcriptId: id, speakerId: segment.speaker.flatMap { speakerIds[$0] }, words: segment.words
                ).inserted(db)
            }
        }
    }

    public func fail(_ id: Int64, error: String) throws {
        try update(id) { _, transcript in
            transcript.status = .failed
            transcript.error = error
        }
    }

    public func enqueue(_ id: Int64) throws {
        try update(id) { _, transcript in
            transcript.status = .queued
            transcript.error = nil
        }
    }

    public func setPlaybackPath(_ path: String, for id: Int64) throws {
        try update(id) { $1.playbackPath = path }
    }

    /// Queues whatever was being recorded or transcribed when the app last quit or crashed.
    public func recoverInterrupted() throws {
        try database.write { db in
            try db.execute(sql: "UPDATE transcript SET status = 'queued' WHERE status IN ('recording', 'transcribing')")
        }
    }

    // MARK: - Editing

    public func rename(_ id: Int64, to title: String) throws {
        try update(id) { $1.title = title }
    }

    public func delete(_ id: Int64) throws {
        _ = try database.write { try Transcript.deleteOne($0, key: id) }
    }

    /// Replaces a segment's text. Empty text deletes the segment.
    public func setText(_ text: String, ofSegment id: Int64) throws {
        try database.write { db in
            guard var segment = try StoredSegment.fetchOne(db, key: id) else { return }
            segment.replaceText(with: text)
            if segment.words.isEmpty { try segment.delete(db) } else { try segment.update(db) }
        }
    }

    public func renameSpeaker(_ id: Int64, to name: String) throws {
        try database.write { db in
            guard var speaker = try Speaker.fetchOne(db, key: id) else { return }
            speaker.name = name
            try speaker.update(db)
        }
    }

    public func setSpeaker(_ speakerId: Int64, ofSegment id: Int64) throws {
        try database.write { db in
            guard var segment = try StoredSegment.fetchOne(db, key: id) else { return }
            segment.speakerId = speakerId
            try segment.update(db)
        }
    }

    // MARK: - AI

    public func add(_ output: AIOutput) throws {
        _ = try database.write { try output.inserted($0) }
    }

    public func deleteOutput(_ id: Int64) throws {
        _ = try database.write { try AIOutput.deleteOne($0, key: id) }
    }

    private func update(_ id: Int64, _ change: (Database, inout Transcript) throws -> Void) throws {
        try database.write { db in
            // Deleted while it was being transcribed: nothing to update.
            guard var transcript = try Transcript.fetchOne(db, key: id) else { return }
            try change(db, &transcript)
            try transcript.update(db)
        }
    }
}
