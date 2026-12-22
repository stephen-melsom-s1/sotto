import AppKit
import SottoSpeech
import SottoStore
import UniformTypeIdentifiers

/// The app's state: the library, and the queue that transcribes what is added to it.
@Observable final class AppModel {
    enum Models: Equatable {
        case notLoaded
        case loading(Double)
        case ready
        case failed(String)
    }

    let store: TranscriptStore
    let recorder: RecorderModel
    let preferences = Preferences()
    let dictation: Dictation
    let folder: URL

    private(set) var models = Models.notLoaded
    var selection: Int64?
    /// A failure to show in an alert.
    var alert: String?

    private let engine = TranscriptionEngine()
    private var worker: Task<Void, Never>?

    init(databasePath: String) throws {
        store = try TranscriptStore(path: databasePath)
        folder = URL(filePath: databasePath).deletingLastPathComponent()
        recorder = RecorderModel(store: store, folder: folder.appending(path: "Recordings", directoryHint: .isDirectory))
        dictation = Dictation(preferences: preferences)
        try store.recoverInterrupted()
        recorder.onChange = { [weak self] id in
            self?.selection = id
            self?.processQueue()
        }
        AppDelegate.recorder = recorder
        processQueue()
    }

    /// Runs `change`, showing any error.
    func attempt(_ change: () throws -> Void) {
        do { try change() } catch { alert = error.localizedDescription }
    }

    // MARK: - Adding files

    func add(_ files: [URL]) {
        attempt {
            for file in files where !file.hasDirectoryPath {
                let added = try store.add(Transcript(
                    title: file.deletingPathExtension().lastPathComponent, source: .file,
                    audioPath: file.path(percentEncoded: false)))
                selection = added.id
            }
        }
        processQueue()
    }

    func importWithPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        // Everything audiovisual, plus containers macOS doesn't know but ffmpeg does.
        panel.allowedContentTypes = [.audiovisualContent] + ["mkv", "ogg", "opus", "webm"].compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK { add(panel.urls) }
    }

    /// Transcribes again, asking first if that would replace a transcript.
    func retry(_ transcript: Transcript) {
        guard let id = transcript.id else { return }
        if transcript.status == .done {
            guard Self.confirm(
                "Transcribe “\(transcript.title)” again?",
                "This replaces the text, including your edits and speaker names.", action: "Transcribe Again")
            else { return }
        }
        attempt { try store.enqueue(id) }
        processQueue()
    }

    static func confirm(_ question: String, _ detail: String, action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = detail
        alert.addButton(withTitle: action).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Deletes a transcript, and moves the audio to the Trash if Sotto made it. Files the user added are left alone.
    func delete(_ transcript: Transcript) {
        guard let id = transcript.id, transcript.status != .recording else { return }
        guard Self.confirm(
            "Delete “\(transcript.title)”?",
            "The transcript, your edits and any summaries can't be recovered. "
                + (transcript.source == .meeting ? "The recording moves to the Trash." : "The original file stays where it is."),
            action: "Delete")
        else { return }
        attempt {
            try store.delete(id)
            let owned = transcript.source == .meeting
                ? [URL(filePath: transcript.audioPath).deletingLastPathComponent()]
                : [transcript.playbackPath.map { URL(filePath: $0) }].compactMap { $0 }
            // Only ever inside Sotto's own folder.
            for url in owned where url.path.hasPrefix(folder.path + "/") {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        }
        if selection == id { selection = nil }
    }

    // MARK: - Transcribing

    private func processQueue() {
        guard worker == nil else { return }
        worker = Task {
            defer { worker = nil }
            while let transcript = next(), let id = transcript.id {
                do {
                    try await prepareModels()
                    let result = try await transcribe(transcript)
                    try store.finish(id, duration: result.duration, segments: result.segments)
                } catch {
                    try? store.fail(id, error: error.localizedDescription)
                }
            }
        }
    }

    private func next() -> Transcript? {
        do { return try store.startNext() } catch {
            alert = error.localizedDescription
            return nil
        }
    }

    func prepareModels() async throws {
        guard models != .ready else { return }
        models = .loading(0)
        do {
            try await engine.prepare { [weak self] progress in
                Task { @MainActor in
                    if case .loading = self?.models { self?.models = .loading(progress) }
                }
            }
            models = .ready
        } catch {
            models = .failed(error.localizedDescription)
            throw error
        }
    }

    private func transcribe(_ transcript: Transcript) async throws -> TranscriptionEngine.Result {
        let audio = URL(filePath: transcript.audioPath)
        if let microphone = transcript.microphonePath {
            return try await engine.transcribeMeeting(microphone: URL(filePath: microphone), system: audio)
        }
        let result = try await engine.transcribe(file: audio)
        // Without a playable copy the transcript is still worth having.
        do {
            if let id = transcript.id, transcript.playbackPath == nil, try await !AudioDecoder.isPlayable(audio) {
                let copy = folder.appending(path: "Converted/\(id).m4a")
                try await AudioDecoder.convert(audio, to: copy)
                try store.setPlaybackPath(copy.path(percentEncoded: false), for: id)
            }
        } catch { alert = "\(transcript.title) can't be played: \(error.localizedDescription)" }
        return result
    }
}
