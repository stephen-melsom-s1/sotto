import SwiftUI

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        TabView {
            Tab("General", systemImage: "gear") { GeneralSettings(model: model) }
            Tab("Dictation", systemImage: "mic") {
                DictationSettings(preferences: model.preferences, dictation: model.dictation)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    let model: AppModel

    var body: some View {
        Form {
            LabeledContent("Speech models") {
                switch model.models {
                case .ready: Text("Ready")
                case .loading(let progress): ProgressView(value: min(progress, 1)).frame(width: 160)
                case .notLoaded, .failed: Button("Load Now") { Task { try? await model.prepareModels() } }
                }
            }
            LabeledContent("Library") {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.folder]) }
            }
        }
    }
}

private struct DictationSettings: View {
    @Bindable var preferences: Preferences
    let dictation: Dictation

    var body: some View {
        Form {
            Section {
                Toggle("Dictate into any app", isOn: $preferences.dictationEnabled)
                    .onChange(of: preferences.dictationEnabled) { dictation.applyPreferences() }
                if dictation.needsPermission {
                    LabeledContent {
                        Button("Open Settings") {
                            NSWorkspace.shared.open(
                                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    } label: {
                        Label("Allow Sotto under Accessibility so it can see the key and type for you.", systemImage: "exclamationmark.triangle")
                    }
                }
                Picker("Hold to talk", selection: $preferences.dictationKey) {
                    ForEach(Preferences.DictationKey.allCases) { Text($0.name).tag($0) }
                }
                Toggle("Leave out \u{201C}um\u{201D} and \u{201C}uh\u{201D}", isOn: $preferences.removesFillerWords)
            } footer: {
                Text("Hold the key, talk, and let go. Pressing any other key while holding it cancels.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
