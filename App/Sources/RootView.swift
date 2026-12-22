import SottoStore
import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel
    @State private var search = ""
    @State private var transcripts: [Transcript] = []
    @State private var isDropTarget = false

    var body: some View {
        NavigationSplitView {
            List(transcripts, id: \.id!, selection: $model.selection) { transcript in
                TranscriptRow(transcript: transcript)
                    .contextMenu {
                        if transcript.status == .done || transcript.status == .failed {
                            Button("Transcribe Again") { model.retry(transcript) }
                        }
                        Button("Delete…", role: .destructive) { model.delete(transcript) }
                            .disabled(transcript.status == .recording)
                    }
            }
            .overlay {
                if transcripts.isEmpty, !search.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .searchable(text: $search, placement: .sidebar, prompt: "Search transcripts")
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    DictationStatus(dictation: model.dictation)
                    ModelStatus(model: model)
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 270)
        } detail: {
            if let id = model.selection {
                TranscriptView(model: model, id: id).id(id)
            } else {
                ContentUnavailableView {
                    Label("No transcript selected", systemImage: "waveform")
                } description: {
                    Text("Drop audio or video files here, or record a meeting.")
                } actions: {
                    Button("Open Files…") { model.importWithPanel() }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Open Files", systemImage: "plus") { model.importWithPanel() }.help("Transcribe files")
                RecordButton(recorder: model.recorder)
                    .tint(model.recorder.isRecording ? .red : nil)
                    .help(model.recorder.isRecording ? "Stop recording" : "Record the microphone and system audio")
                if let since = model.recorder.since {
                    Text(since, style: .timer).monospacedDigit().foregroundStyle(.red).padding(.horizontal, 6)
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls.filter(\.isFileURL))
            return true
        } isTargeted: { isDropTarget = $0 }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 3).padding(4).allowsHitTesting(false)
            }
        }
        .task(id: search) {
            do {
                for try await found in model.store.transcripts(matching: search) { transcripts = found }
            } catch is CancellationError {
            } catch { model.alert = error.localizedDescription }
        }
        .alert(
            "Something went wrong", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })
        ) {} message: { Text(model.alert ?? "") }
        .alert(
            "Recording",
            isPresented: Binding(get: { model.recorder.error != nil }, set: { if !$0 { model.recorder.dismissError() } })
        ) {} message: { Text(model.recorder.error ?? "") }
        .frame(minWidth: 760, minHeight: 420)
    }
}

private struct TranscriptRow: View {
    let transcript: Transcript

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(transcript.title).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            switch transcript.status {
            case .recording: Image(systemName: "record.circle.fill").foregroundStyle(.red)
            case .transcribing: ProgressView().controlSize(.small)
            case .queued: Image(systemName: "clock").foregroundStyle(.secondary)
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            case .done: EmptyView()
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let date = transcript.createdAt.formatted(date: .abbreviated, time: .shortened)
        switch transcript.status {
        case .recording: return "Recording…"
        case .queued: return "Waiting"
        case .transcribing: return "Transcribing…"
        case .failed: return "Failed"
        case .done:
            let length = transcript.duration.map { Duration.seconds($0).formatted(.time(pattern: $0 >= 3600 ? .hourMinuteSecond : .minuteSecond)) }
            return [date, length].compactMap { $0 }.joined(separator: " · ")
        }
    }
}

/// Points out that dictation is off or can't work yet; otherwise the key just does nothing.
private struct DictationStatus: View {
    let dictation: Dictation
    @AppStorage("hidesDictationHint") private var isHidden = false

    var body: some View {
        if dictation.needsPermission {
            VStack(alignment: .leading, spacing: 6) {
                Label("Dictation needs permission", systemImage: "exclamationmark.triangle.fill").font(.callout.bold())
                Text("Turn on Sotto under Privacy & Security ▸ Accessibility.").font(.caption).foregroundStyle(.secondary)
                Button("Open System Settings") { Dictation.openAccessibilitySettings() }
            }
            .padding(12)
        } else if !dictation.preferences.dictationEnabled, !isHidden {
            VStack(alignment: .leading, spacing: 6) {
                Label("Dictation is off", systemImage: "mic.slash").font(.callout.bold())
                Text("Hold \(dictation.preferences.dictationKey.name) and talk to type in any app.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Turn On") { dictation.setEnabled(true) }
                    Button("Not Now") { isHidden = true }.buttonStyle(.borderless)
                }
            }
            .padding(12)
        }
    }
}

/// Shows the first-use model download.
private struct ModelStatus: View {
    let model: AppModel

    var body: some View {
        switch model.models {
        case .loading(let progress):
            VStack(alignment: .leading, spacing: 4) {
                Text(progress < 0.99 ? "Getting speech models ready" : "Optimizing for this Mac").font(.caption)
                ProgressView(value: min(progress, 1))
                Text("The first time takes a few minutes").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(12)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle").font(.caption).padding(12)
        case .notLoaded, .ready: EmptyView()
        }
    }
}
