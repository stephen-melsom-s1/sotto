import SwiftUI

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        Form {
            LabeledContent("Speech models") {
                switch model.models {
                case .ready: Text("Ready")
                case .loading(let progress): ProgressView(value: min(progress, 1)).frame(width: 160)
                case .notLoaded, .failed:
                    Button("Download Now") { Task { try? await model.prepareModels() } }
                }
            }
            LabeledContent("Library") {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.folder]) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
    }
}
