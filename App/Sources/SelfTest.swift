import AppKit
import SottoAI
import SottoExport
import SottoStore
import SwiftUI

/// Lets scripts check the real app, permissions included, on a temporary library. Set with `open --env`:
/// - `SOTTO_DB`: the library to use.
/// - `SOTTO_SELF_TEST`: where to write the report.
/// - `SOTTO_SELF_TEST_FILES`: files to transcribe, one per line. Without it, records five seconds instead.
/// - `SOTTO_SELF_TEST_DICTATION`: dictate for five seconds instead, without typing the result anywhere.
/// - `SOTTO_SELF_TEST_AI`: also summarize the first transcript. Choose the provider with `--args -aiProvider ollama …`.
/// - `SOTTO_SELF_TEST_SETTINGS`: also show this settings tab (general, ai or dictation) in a window of its own.
/// - `SOTTO_SELF_TEST_STAY`: keep the app open afterwards.
///
/// Not command-line arguments: AppKit takes those for documents to open, and then no window appears.
enum SelfTest {
    static func runIfRequested(_ model: AppModel) async {
        let environment = ProcessInfo.processInfo.environment
        // Never on the real library.
        guard TranscriptStore.defaultPath() != TranscriptStore.defaultPath(environment: [:]),
            let report = environment["SOTTO_SELF_TEST"].map({ URL(filePath: $0) })
        else { return }
        var lines: [String] = []
        if let files = environment["SOTTO_SELF_TEST_FILES"] {
            model.add(files.split(separator: "\n").map { URL(filePath: String($0)) })
        } else if environment["SOTTO_SELF_TEST_DICTATION"] != nil {
            model.dictation.begin()
            for _ in 0..<5 {
                try? await Task.sleep(for: .seconds(1))
                lines.append("live: \(model.dictation.text)")
            }
            let released = ContinuousClock.now
            await model.dictation.end(inserting: false)
            lines.append("final after \(ContinuousClock.now - released): \(model.dictation.text) [\(model.dictation.state)]")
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
            lines.append(try await sidebar(model))
            for transcript in try model.store.fetchTranscripts() {
                lines.append("\(transcript.title): \(transcript.status.rawValue) \(transcript.duration ?? 0)s \(transcript.error ?? "")")
                if transcript.status == .done { lines.append(await playback(of: transcript)) }
                if let detail = try model.store.fetchDetail(of: transcript.id!) {
                    lines.append(TranscriptExporter.prompt(segments: detail.exportSegments))
                }
            }
            if environment["SOTTO_SELF_TEST_AI"] != nil, let id = try model.store.fetchTranscripts().first?.id,
                let detail = try model.store.fetchDetail(of: id)
            {
                let assistant = Assistant()
                assistant.run(.builtIn[0], on: detail, preferences: model.preferences, store: model.store)
                while assistant.isBusy { try await Task.sleep(for: .milliseconds(100)) }
                lines.append("summary: \(try model.store.fetchDetail(of: id)?.outputs.first?.text ?? "none") \(assistant.error ?? "")")
            }
        } catch { lines.append("error: \(error.localizedDescription)") }
        if let tab = environment["SOTTO_SELF_TEST_SETTINGS"] {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, tab: tab)))
            window.isReleasedWhenClosed = false
            window.makeKeyAndOrderFront(nil)
        }
        // Its own task, because closing the window cancels this one.
        lines.append(await Task { await dockIcon() }.value)
        try? lines.joined(separator: "\n").appending("\n").write(to: report, atomically: true, encoding: .utf8)
        if environment["SOTTO_SELF_TEST_STAY"] == nil { NSApp.terminate(nil) }
    }

    /// Closes the main window and opens the app again, as from Finder or Spotlight.
    private static func dockIcon() async -> String {
        func state() -> String { NSApp.activationPolicy() == .regular ? "shown" : "hidden" }
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true }) else {
            return "dock icon: main window not found"
        }
        let open = state()
        window.performClose(nil)
        try? await Task.sleep(for: .seconds(1))
        let closed = state()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = false
        _ = try? await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
        try? await Task.sleep(for: .seconds(1))
        return "dock icon: \(open) with a window, \(closed) without, \(state()) when opened again (window visible: \(window.isVisible))"
    }

    /// Selects each sidebar row as a click would. SwiftUI ignores clicks, without a warning, if the row and selection types differ.
    private static func sidebar(_ model: AppModel) async throws -> String {
        func table(in view: NSView) -> NSTableView? {
            view as? NSTableView ?? view.subviews.lazy.compactMap { table(in: $0) }.first
        }
        guard let table = NSApp.windows.lazy.compactMap({ $0.contentView.flatMap { table(in: $0) } }).first else {
            return "sidebar: not found"
        }
        let ids = try model.store.fetchTranscripts().map(\.id)
        var opened = 0
        for (row, id) in ids.enumerated() {
            model.selection = nil
            try await Task.sleep(for: .milliseconds(300))
            table.selectRowIndexes([row], byExtendingSelection: false)
            try await Task.sleep(for: .milliseconds(300))
            if model.selection == id { opened += 1 }
        }
        return "sidebar: \(opened) of \(ids.count) rows open when selected"
    }

    private static func playback(of transcript: Transcript) async -> String {
        let player = Player()
        await player.load(transcript)
        defer { player.close() }
        guard player.isAvailable else { return "playback: unavailable" }
        player.seek(to: 1)
        player.toggle()
        try? await Task.sleep(for: .seconds(1))
        return String(format: "playback: %.1fs long, from 1.0 to %.1f in a second", player.duration, player.time)
    }
}
