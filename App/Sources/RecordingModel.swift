import AppKit
import SottoCapture

@Observable final class RecordingModel {
    enum State {
        case idle
        case recording(since: Date)
    }

    private(set) var state = State.idle
    private(set) var report = ""
    private(set) var folder: URL?

    private var microphone: MicrophoneRecorder?
    private var system: SystemAudioRecorder?

    static let recordings = URL.applicationSupportDirectory.appending(path: "Sotto/Recordings", directoryHint: .isDirectory)

    func start() async {
        guard case .idle = state else { return }
        let started = Date.now
        do {
            try await MicrophoneRecorder.requestAccess()
            let name = started.formatted(.verbatim(
                "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
                timeZone: .current, calendar: .init(identifier: .gregorian)))
            let folder = Self.recordings.appending(path: name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let microphone = MicrophoneRecorder()
            let system = SystemAudioRecorder()
            try system.start(writingTo: folder.appending(path: "system.caf"))
            do {
                try microphone.start(writingTo: folder.appending(path: "mic.caf"))
            } catch {
                _ = try? system.stop()
                throw error
            }
            (self.microphone, self.system, self.folder) = (microphone, system, folder)
            report = ""
            state = .recording(since: started)
        } catch {
            report = error.localizedDescription
        }
    }

    func stop() {
        guard case .recording = state else { return }
        report = [
            describe("Microphone") { try microphone?.stop() },
            describe("System audio") { try system?.stop() },
        ].joined(separator: "\n")
        (microphone, system) = (nil, nil)
        state = .idle
    }

    private func describe(_ track: String, _ stop: () throws -> TrackSummary?) -> String {
        do {
            guard let summary = try stop() else { return "\(track): not recorded" }
            let silent = summary.peak == 0 ? " (silent: check permission in System Settings)" : ""
            return String(format: "%@: %.1f s, peak %.3f%@", track, summary.duration, summary.peak, silent)
        } catch {
            return "\(track): \(error.localizedDescription)"
        }
    }

    /// `--self-test <report file>` records five seconds, writes the report and quits, so scripts can check permissions.
    func runSelfTestIfRequested() async {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--self-test"), index + 1 < arguments.count else { return }
        await start()
        if case .recording = state {
            try? await Task.sleep(for: .seconds(5))
            stop()
        }
        let text = report + "\n" + (folder?.path ?? "no recording") + "\n"
        try? text.write(toFile: arguments[index + 1], atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }
}
