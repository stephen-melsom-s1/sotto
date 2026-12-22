import AppKit
import SottoCapture
import SottoStore

@Observable final class RecorderModel {
    private(set) var since: Date?
    private(set) var error: String?
    /// Called with the transcript when a recording starts and when it is ready to transcribe.
    @ObservationIgnored var onChange: (Int64) -> Void = { _ in }

    private let store: TranscriptStore
    private let folder: URL
    private var recording: (id: Int64, recorder: MeetingRecorder)?
    private var isStarting = false
    private var activity: (any NSObjectProtocol)?

    var isRecording: Bool { since != nil }

    init(store: TranscriptStore, folder: URL) {
        self.store = store
        self.folder = folder
    }

    func start() async {
        guard recording == nil, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        error = nil
        do {
            try await Microphone.requestAccess()
            let now = Date.now
            let folder = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            let system = folder.appending(path: "system.caf"), microphone = folder.appending(path: "microphone.caf")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let recorder: MeetingRecorder
            do {
                recorder = try MeetingRecorder(microphoneURL: microphone, systemURL: system)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
            // Saved right away, so a crash loses nothing: the next launch transcribes what was recorded.
            let transcript = try store.add(Transcript(
                title: "Meeting, \(now.formatted(date: .abbreviated, time: .shortened))", source: .meeting, status: .recording,
                createdAt: now, audioPath: system.path(percentEncoded: false),
                microphonePath: microphone.path(percentEncoded: false)))
            recording = (transcript.id!, recorder)
            since = now
            // Nobody touches the Mac during a long call, so it would fall asleep.
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Recording a meeting")
            onChange(transcript.id!)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func stop() {
        guard let (id, recorder) = recording else { return }
        recording = nil
        since = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        do {
            let summary = try recorder.stop()
            if summary.system.peak == 0 {
                error = """
                    No system audio was recorded. If someone was talking, allow Sotto in System Settings ▸ Privacy & \
                    Security ▸ Screen & System Audio Recording.
                    """
            }
        } catch {
            self.error = "The recording may be incomplete: \(error.localizedDescription)"
        }
        do { try store.enqueue(id) } catch { self.error = error.localizedDescription }
        onChange(id)
    }

    func dismissError() { error = nil }
}
