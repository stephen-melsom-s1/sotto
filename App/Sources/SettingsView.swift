import SottoAI
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @State var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", systemImage: "gear", value: "general") { GeneralSettings(model: model) }
            Tab("AI", systemImage: "sparkles", value: "ai") { AISettings(preferences: model.preferences) }
            Tab("Dictation", systemImage: "mic", value: "dictation") {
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
                Picker("Clean up with AI before typing", selection: $preferences.dictationCleanup) {
                    Text("Off").tag(Preferences.AIProvider?.none)
                    ForEach(Preferences.AIProvider.allCases) { Text($0.name).tag(Optional($0)) }
                }
                if let provider = preferences.dictationCleanup {
                    Text(preferences.problem(with: provider)
                        ?? "Slower. Everything you dictate goes to \(preferences.destination(of: provider)).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Hold the key, talk, and let go. Pressing any other key while holding it cancels.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct AISettings: View {
    @Bindable var preferences: Preferences
    @State private var profiles: [String] = []
    @State private var ollamaModels: [String] = []
    @State private var ollamaProblem: String?
    @State private var editing: PromptTemplate?

    var body: some View {
        Form {
            Section("Amazon Bedrock") {
                Picker("AWS profile", selection: $preferences.awsProfile) {
                    Text("Choose…").tag("")
                    ForEach(profiles, id: \.self) { Text($0).tag($0) }
                }
                TextField("Region", text: $preferences.awsRegion)
                TextField("Model or inference profile ID", text: $preferences.bedrockModel)
            }
            Section("Ollama") {
                Picker("Model", selection: $preferences.ollamaModel) {
                    Text("Choose…").tag("")
                    ForEach(ollamaModels, id: \.self) { Text($0).tag($0) }
                }
                if let ollamaProblem { Text(ollamaProblem).font(.caption).foregroundStyle(.secondary) }
            }
            Section("Your prompts") {
                ForEach(preferences.customPrompts) { prompt in
                    LabeledContent(prompt.name) {
                        Button("Edit") { editing = prompt }
                        Button("Delete", role: .destructive) { preferences.customPrompts.removeAll { $0.id == prompt.id } }
                    }
                }
                Button("Add Prompt…") { editing = PromptTemplate(id: UUID().uuidString, name: "", instructions: "") }
            }
        }
        .task {
            profiles = AWSProfiles.names()
            do {
                ollamaModels = try await OllamaProvider.installedModels(baseURL: preferences.ollamaURL)
                ollamaProblem = ollamaModels.isEmpty ? "No models installed. Get one with `ollama pull <name>` in Terminal." : nil
            } catch { ollamaProblem = error.localizedDescription }
        }
        .sheet(item: $editing) { prompt in
            PromptEditor(prompt: prompt) { saved in
                if let index = preferences.customPrompts.firstIndex(where: { $0.id == saved.id }) {
                    preferences.customPrompts[index] = saved
                } else {
                    preferences.customPrompts.append(saved)
                }
            }
        }
    }
}

private struct PromptEditor: View {
    @State var prompt: PromptTemplate
    let save: (PromptTemplate) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            TextField("Name", text: $prompt.name)
            TextField("Instructions", text: $prompt.instructions, prompt: Text("What to do with the transcript"), axis: .vertical)
                .lineLimit(6...12)
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    save(prompt)
                    dismiss()
                }
                .disabled(prompt.name.isEmpty || prompt.instructions.isEmpty)
            }
        }
    }
}
