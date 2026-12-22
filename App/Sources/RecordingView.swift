import SwiftUI

struct RecordingView: View {
    let recording: RecordingModel

    var body: some View {
        VStack(spacing: 16) {
            switch recording.state {
            case .idle:
                Button("Record", systemImage: "record.circle") { Task { await recording.start() } }
            case .recording(let since):
                Label { Text(since, style: .timer).monospacedDigit() } icon: {
                    Image(systemName: "record.circle.fill").foregroundStyle(.red)
                }
                Button("Stop", systemImage: "stop.fill") { recording.stop() }
            }
            if !recording.report.isEmpty {
                Text(recording.report).textSelection(.enabled)
                if let folder = recording.folder {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                }
            }
        }
        .controlSize(.large)
        .padding(28)
        .frame(width: 420)
    }
}
