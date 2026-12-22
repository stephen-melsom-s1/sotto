import AppKit
import SottoExport

/// Lets scripts check the real app, permissions included, on a temporary library. Set with `open --env`:
/// - `SOTTO_DB`: the library to use.
/// - `SOTTO_SELF_TEST`: where to write the report.
/// - `SOTTO_SELF_TEST_FILES`: files to transcribe, one per line. Without it, records five seconds instead.
/// - `SOTTO_SELF_TEST_STAY`: keep the app open afterwards.
///
/// Not command-line arguments: AppKit takes those for documents to open, and then no window appears.
enum SelfTest {
    static func runIfRequested(_ model: AppModel) async {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SOTTO_DB"] != nil, let report = environment["SOTTO_SELF_TEST"].map({ URL(filePath: $0) }) else { return }
        var lines: [String] = []
        if let files = environment["SOTTO_SELF_TEST_FILES"] {
            model.add(files.split(separator: "\n").map { URL(filePath: String($0)) })
        } else {
            await model.recorder.start()
            if model.recorder.isRecording {
                try? await Task.sleep(for: .seconds(5))
                model.recorder.stop()
            }
            if let error = model.recorder.error { lines.append("recorder: \(error)") }
        }
        do {
            while try model.store.fetchTranscripts().contains(where: { [.queued, .transcribing].contains($0.status) }) {
                try await Task.sleep(for: .milliseconds(200))
            }
            for transcript in try model.store.fetchTranscripts() {
                lines.append("\(transcript.title): \(transcript.status.rawValue) \(transcript.duration ?? 0)s \(transcript.error ?? "")")
                if let detail = try model.store.fetchDetail(of: transcript.id!) {
                    lines.append(TranscriptExporter.prompt(segments: detail.exportSegments))
                }
            }
        } catch { lines.append("error: \(error.localizedDescription)") }
        try? lines.joined(separator: "\n").appending("\n").write(to: report, atomically: true, encoding: .utf8)
        if environment["SOTTO_SELF_TEST_STAY"] == nil { NSApp.terminate(nil) }
    }
}
