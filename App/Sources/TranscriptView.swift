import SottoExport
import SottoStore
import SottoTranscript
import SwiftUI
import UniformTypeIdentifiers

struct TranscriptView: View {
    let model: AppModel
    let id: Int64

    @State private var detail: TranscriptDetail?
    @State private var player = Player()
    @State private var renaming: Speaker?
    @State private var newName = ""
    @AppStorage("showsAssistant") private var showsAssistant = false

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            do {
                for try await value in model.store.detail(of: id) { detail = value }
            } catch is CancellationError {
            } catch { model.alert = error.localizedDescription }
        }
        .task(id: playbackKey) {
            if let transcript = detail?.transcript, transcript.status == .done { await player.load(transcript) }
        }
        .onDisappear { player.close() }
        .alert("Rename Speaker", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if let speaker = renaming?.id, !name.isEmpty { model.attempt { try model.store.renameSpeaker(speaker, to: name) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Changes the name everywhere in this transcript.") }
    }

    private var playbackKey: String? {
        detail.map { "\($0.transcript.status) \($0.transcript.playbackPath ?? "")" }
    }

    @ViewBuilder private func content(_ detail: TranscriptDetail) -> some View {
        let transcript = detail.transcript
        switch transcript.status {
        case .recording:
            ContentUnavailableView {
                Label("Recording", systemImage: "record.circle.fill").foregroundStyle(.red)
            } description: {
                Text("Your microphone and everything this Mac plays are being recorded. The transcript appears when you stop.")
            } actions: { RecordButton(recorder: model.recorder) }
        case .queued, .transcribing:
            ContentUnavailableView {
                ProgressView()
                Text(transcript.status == .queued ? "Waiting" : "Transcribing").font(.title2)
            }
        case .failed:
            ContentUnavailableView {
                Label("Couldn't transcribe this", systemImage: "exclamationmark.triangle")
            } description: { Text(transcript.error ?? "") } actions: { Button("Try Again") { model.retry(transcript) } }
        case .done:
            segments(detail)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if player.isAvailable { PlayerBar(player: player) }
                }
                .navigationTitle(Binding(
                    get: { transcript.title },
                    set: { title in if !title.isEmpty { model.attempt { try model.store.rename(id, to: title) } } }))
                .toolbar {
                    ExportMenu(model: model, detail: detail)
                    Button("Assistant", systemImage: "sparkles") { showsAssistant.toggle() }
                        .help("Summaries and chat")
                        .keyboardShortcut("i", modifiers: [.command, .option])
                }
                .inspector(isPresented: $showsAssistant) {
                    AssistantPanel(model: model, detail: detail).inspectorColumnWidth(min: 280, ideal: 340, max: 520)
                }
        }
    }

    private func segments(_ detail: TranscriptDetail) -> some View {
        ScrollViewReader { proxy in
            let current = player.isAvailable && player.time > 0
                ? detail.segments.last { $0.start <= player.time + 0.05 }?.id : nil
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(detail.segments) { segment in
                        SegmentRow(
                            segment: segment, speakers: detail.speakers, time: segment.id == current ? player.time : nil,
                            seek: { player.seek(to: $0) },
                            setText: { text in model.attempt { try model.store.setText(text, ofSegment: segment.id!) } },
                            setSpeaker: { speaker in model.attempt { try model.store.setSpeaker(speaker, ofSegment: segment.id!) } },
                            rename: { speaker in (newName, renaming) = (speaker.name, speaker) })
                        .id(segment.id)
                    }
                }
                .padding(20)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .overlay {
                if detail.segments.isEmpty { ContentUnavailableView("No speech found", systemImage: "waveform.slash") }
            }
            .onChange(of: current) { _, current in
                if player.isPlaying, let current { withAnimation { proxy.scrollTo(current, anchor: .center) } }
            }
        }
    }
}

private struct SegmentRow: View {
    let segment: StoredSegment
    let speakers: [Speaker]
    /// The playback position, while this segment is playing.
    let time: Double?
    let seek: (Double) -> Void
    let setText: (String) -> Void
    let setSpeaker: (Int64) -> Void
    let rename: (Speaker) -> Void

    @State private var draft: String?
    @State private var isHovering = false
    @FocusState private var isEditing: Bool

    private static let colors: [Color] = [.blue, .orange, .green, .purple, .pink, .teal, .indigo, .brown]

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                if let index = speakers.firstIndex(where: { $0.id == segment.speakerId }) {
                    Menu(speakers[index].name) {
                        Button("Rename \(speakers[index].name)…") { rename(speakers[index]) }
                        if speakers.count > 1 {
                            Divider()
                            ForEach(speakers.filter { $0.id != segment.speakerId }) { other in
                                Button("Change to \(other.name)") { setSpeaker(other.id!) }
                            }
                        }
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .fontWeight(.semibold)
                    .foregroundStyle(Self.colors[index % Self.colors.count])
                }
                Button(TranscriptExporter.clock(segment.start)) { seek(segment.start) }
                    .buttonStyle(.plain).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                Button("Edit", systemImage: "pencil") { draft = segment.text; isEditing = true }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .opacity(isHovering && draft == nil ? 1 : 0)
            }
            if draft != nil {
                editor
            } else {
                Text(text)
                    .textSelection(.enabled)
                    .lineSpacing(3)
                    .tint(.primary)
                    .environment(\.openURL, OpenURLAction { url in
                        if let index = Int(url.lastPathComponent), segment.words.indices.contains(index) {
                            seek(segment.words[index].start)
                        }
                        return .handled
                    })
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
    }

    private var editor: some View {
        VStack(alignment: .trailing) {
            TextField("Text", text: Binding(get: { draft ?? "" }, set: { draft = $0 }), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .focused($isEditing)
                .onSubmit(save)
                .onExitCommand { draft = nil }
            HStack {
                Button("Cancel") { draft = nil }
                Button("Save", action: save).buttonStyle(.borderedProminent)
            }
        }
    }

    private func save() {
        if let draft, draft != segment.text { setText(draft) }
        draft = nil
    }

    /// Each word links to its own index, which makes words clickable while the text still wraps and selects normally.
    private var text: AttributedString {
        let playing = time.flatMap { time in segment.words.lastIndex { $0.start <= time + 0.05 } }
        return segment.words.enumerated().reduce(into: AttributedString()) { result, item in
            var word = AttributedString(item.element.text)
            word.link = URL(string: "sotto-word:/\(item.offset)")
            word.foregroundColor = .primary
            if item.offset == playing { word.backgroundColor = .accentColor.opacity(0.35) }
            result += (item.offset > 0 ? AttributedString(" ") : AttributedString()) + word
        }
    }
}

private struct ExportMenu: View {
    let model: AppModel
    let detail: TranscriptDetail

    var body: some View {
        Menu("Export", systemImage: "square.and.arrow.up") {
            Button("Copy Text") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(content(.txt), forType: .string)
            }
            Divider()
            ForEach(ExportFormat.allCases) { format in
                Button("\(format.name) (.\(format.rawValue))…") { save(format) }
            }
        }
        .disabled(detail.segments.isEmpty)
    }

    private func content(_ format: ExportFormat) -> String {
        TranscriptExporter.export(title: detail.transcript.title, segments: detail.exportSegments, as: format)
    }

    private func save(_ format: ExportFormat) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = detail.transcript.title.replacing("/", with: "-").replacing(":", with: ".") + "." + format.rawValue
        if let type = UTType(filenameExtension: format.rawValue) { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.attempt { try content(format).write(to: url, atomically: true, encoding: .utf8) }
    }
}
