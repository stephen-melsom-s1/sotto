import SottoStore
import SwiftUI

@main struct SottoApp: App {
    @State private var launch = Launch.make()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    enum Launch {
        case ready(AppModel)
        case failed(String)

        static func make() -> Launch {
            do {
                return .ready(try AppModel(databasePath: TranscriptStore.defaultPath()))
            } catch {
                return .failed(error.localizedDescription)
            }
        }
    }

    var body: some Scene {
        Window("Sotto", id: "main") {
            switch launch {
            case .ready(let model):
                RootView(model: model).task { await SelfTest.runIfRequested(model) }
            case .failed(let message):
                ContentUnavailableView(
                    "Sotto couldn't open its library", systemImage: "exclamationmark.triangle", description: Text(message))
            }
        }
        .defaultSize(width: 1080, height: 720)
        // Otherwise quitting with the window closed makes the next launch show nothing.
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.presented)
        .commands {
            if case .ready(let model) = launch { SottoCommands(model: model) }
        }

        MenuBarExtra {
            if case .ready(let model) = launch { MenuBarMenu(model: model) }
        } label: {
            if case .ready(let model) = launch, model.recorder.isRecording {
                Image(systemName: "record.circle.fill").accessibilityLabel("Sotto is recording")
            } else {
                Image(systemName: "waveform").accessibilityLabel("Sotto")
            }
        }

        Settings {
            if case .ready(let model) = launch { SettingsView(model: model) }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var recorder: RecorderModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NotificationCenter.default
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification] {
            center.addObserver(self, selector: #selector(windowsChanged), name: name, object: nil)
        }
    }

    /// Waits a turn, because a closing window still counts as visible.
    @objc private func windowsChanged() { Task { updateDockIcon() } }

    /// Shows the Dock icon only while there is a window, so Sotto otherwise lives in the menu bar.
    private func updateDockIcon() {
        guard !NSApp.isHidden else { return }
        // Leaves out the dictation overlay and the menu bar item.
        let hasWindow = NSApp.windows.contains { $0.styleMask.contains(.titled) && ($0.isVisible || $0.isMiniaturized) }
        let policy: NSApplication.ActivationPolicy = hasWindow ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        // Without a Dock icon, macOS opens windows behind the app in front.
        if hasWindow { NSApp.activate() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recorder = Self.recorder, recorder.isRecording else { return .terminateNow }
        guard AppModel.confirm(
            "Stop recording and quit?", "What was recorded so far is kept, and transcribed the next time you open Sotto.",
            action: "Stop and Quit")
        else { return .terminateCancel }
        recorder.stop()
        return .terminateNow
    }

    /// Recording and dictation carry on from the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct SottoCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Files…") { model.importWithPanel() }.keyboardShortcut("o")
            RecordButton(recorder: model.recorder).keyboardShortcut("r")
        }
    }
}

struct MenuBarMenu: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let since = model.recorder.since {
            Text("Recording since \(since, format: .dateTime.hour().minute())")
        }
        RecordButton(recorder: model.recorder)
        if let error = model.recorder.error { Text(error) }
        Divider()
        Toggle(
            "Dictation (hold \(model.preferences.dictationKey.name))",
            isOn: Binding(get: { model.preferences.dictationEnabled }, set: model.dictation.setEnabled))
        if model.dictation.needsPermission {
            Button("Allow Accessibility Access for Dictation…") { Dictation.openAccessibilitySettings() }
        }
        Divider()
        Button("Open Sotto") {
            openWindow(id: "main")
            NSApp.activate()
        }
        SettingsLink()
        Divider()
        Button("Quit Sotto") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

struct RecordButton: View {
    let recorder: RecorderModel

    var body: some View {
        if recorder.isRecording {
            Button("Stop Recording", systemImage: "stop.fill") { recorder.stop() }
        } else {
            Button("Record Meeting", systemImage: "record.circle") { Task { await recorder.start() } }
        }
    }
}
