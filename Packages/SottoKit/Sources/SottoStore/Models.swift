import Foundation
import GRDB
import SottoTranscript

public struct Transcript: Codable, Sendable, Identifiable, Hashable, FetchableRecord, MutablePersistableRecord {
    public enum Source: String, Codable, Sendable { case file, meeting }

    public enum Status: String, Codable, Sendable { case recording, queued, transcribing, done, failed }

    public var id: Int64?
    public var title: String
    public var source: Source
    public var status: Status
    public var createdAt: Date
    public var duration: Double?
    public var error: String?
    /// The file to transcribe, or a meeting's system track.
    public var audioPath: String
    /// A meeting's microphone track.
    public var microphonePath: String?
    /// A converted copy, when the original can't be played.
    public var playbackPath: String?

    public init(
        title: String, source: Source, status: Status = .queued, createdAt: Date = .now, audioPath: String,
        microphonePath: String? = nil
    ) {
        self.title = title
        self.source = source
        self.status = status
        self.createdAt = createdAt
        self.audioPath = audioPath
        self.microphonePath = microphonePath
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct Speaker: Codable, Sendable, Identifiable, Hashable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var transcriptId: Int64
    public var name: String

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct StoredSegment: Codable, Sendable, Identifiable, Equatable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "segment"

    public var id: Int64?
    public var transcriptId: Int64
    public var speakerId: Int64?
    public var start: Double
    public var words: [Word]
    /// The words as text, for searching.
    public private(set) var text: String

    init(transcriptId: Int64, speakerId: Int64?, words: [Word]) {
        self.transcriptId = transcriptId
        self.speakerId = speakerId
        self.start = words.first?.start ?? 0
        self.words = words
        self.text = words.map(\.text).joined(separator: " ")
    }

    mutating func replaceText(with text: String) {
        words = Retiming.words(for: text, from: words)
        start = words.first?.start ?? start
        self.text = words.map(\.text).joined(separator: " ")
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// Something an AI model wrote about a transcript.
public struct AIOutput: Codable, Sendable, Identifiable, Hashable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var transcriptId: Int64
    public var prompt: String
    /// The provider and model, as shown to the user.
    public var model: String
    public var text: String
    public var createdAt: Date

    public init(transcriptId: Int64, prompt: String, model: String, text: String, createdAt: Date = .now) {
        self.transcriptId = transcriptId
        self.prompt = prompt
        self.model = model
        self.text = text
        self.createdAt = createdAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// Everything shown for one transcript.
public struct TranscriptDetail: Sendable, Equatable {
    public var transcript: Transcript
    public var speakers: [Speaker]
    public var segments: [StoredSegment]
    public var outputs: [AIOutput]

    public func speakerName(_ id: Int64?) -> String? {
        id.flatMap { id in speakers.first { $0.id == id }?.name }
    }

    public var exportSegments: [Segment] {
        segments.map { Segment(speaker: speakerName($0.speakerId), words: $0.words) }
    }
}
