import SottoAI
import SottoExport
import SottoStore
import SwiftUI

/// Runs AI requests about one transcript. Nothing is sent until the user asks.
@Observable final class Assistant {
    private(set) var history: [ChatMessage] = []
    /// The prompt being answered; nil while chatting or idle.
    private(set) var running: PromptTemplate?
    private(set) var reply = ""
    private(set) var error: String?
    private var task: Task<Void, Never>?

    var isBusy: Bool { task != nil }

    func run(_ template: PromptTemplate, on detail: TranscriptDetail, preferences: Preferences, store: TranscriptStore) {
        guard let id = detail.transcript.id else { return }
        running = template
        start(preferences) { assistant in
            assistant.run(template, transcript: TranscriptExporter.prompt(segments: detail.exportSegments))
        } finish: { text in
            try store.add(AIOutput(transcriptId: id, prompt: template.name, model: preferences.destination(of: preferences.aiProvider), text: text))
        }
    }

    func ask(_ question: String, about detail: TranscriptDetail, preferences: Preferences) {
        history.append(ChatMessage(role: .user, text: question))
        let history = history
        start(preferences) { assistant in
            assistant.chat(history: history, transcript: TranscriptExporter.prompt(segments: detail.exportSegments))
        } finish: { [weak self] text in
            // Cleared while the answer was coming in.
            guard let self, self.history == history else { return }
            self.history.append(ChatMessage(role: .assistant, text: text))
        }
    }

    func stop() { task?.cancel() }

    func clearChat() {
        stop()
        history = []
        error = nil
    }

    private func start(
        _ preferences: Preferences, _ request: @escaping (TranscriptAssistant) -> AsyncThrowingStream<String, any Error>,
        finish: @escaping (String) throws -> Void
    ) {
        task?.cancel()
        error = nil
        reply = ""
        task = Task {
            do {
                for try await text in request(try preferences.assistant()) { reply += text }
            } catch is CancellationError {
            } catch { self.error = error.localizedDescription }
            // Keep what arrived, even if it was cut short.
            let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            do { if !text.isEmpty { try finish(text) } } catch { self.error = error.localizedDescription }
            // A question without an answer would confuse the next one.
            if text.isEmpty, running == nil, history.last?.role == .user { history.removeLast() }
            (task, running, reply) = (nil, nil, "")
        }
    }
}

struct AssistantPanel: View {
    let model: AppModel
    let detail: TranscriptDetail

    @State private var assistant = Assistant()
    @State private var question = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        prompts
                        if let running = assistant.running { card(running.name, assistant.reply, isRunning: true) }
                        if let error = assistant.error {
                            Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled).foregroundStyle(.orange)
                        }
                        ForEach(detail.outputs) { output in
                            card(output.prompt, output.text, footer: output.model) {
                                model.attempt { try model.store.deleteOutput(output.id!) }
                            }
                        }
                        chat
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(14)
                }
                .onChange(of: assistant.history.count) { proxy.scrollTo("end") }
            }
            Divider()
            input
        }
        .onDisappear { assistant.stop() }
    }

    private var isReady: Bool { model.preferences.problem(with: model.preferences.aiProvider) == nil && !assistant.isBusy }

    private var prompts: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(PromptTemplate.builtIn + model.preferences.customPrompts) { template in
                Button {
                    assistant.run(template, on: detail, preferences: model.preferences, store: model.store)
                } label: {
                    Label(template.name, systemImage: "sparkles").frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .disabled(!isReady)
            Destination(preferences: model.preferences)
        }
    }

    private func card(
        _ title: String, _ text: String, footer: String? = nil, isRunning: Bool = false, delete: (() -> Void)? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if isRunning {
                    ProgressView().controlSize(.small)
                    Button("Stop", systemImage: "stop.fill") { assistant.stop() }
                } else {
                    Button("Copy", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                    .help("Copy")
                    if let delete { Button("Delete", systemImage: "trash", action: delete).help("Delete") }
                }
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            MarkdownText(text)
            if let footer { Text(footer).font(.caption2).foregroundStyle(.tertiary) }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }

    @ViewBuilder private var chat: some View {
        if !assistant.history.isEmpty {
            HStack {
                Text("Chat").font(.headline)
                Spacer()
                Button("Clear") { assistant.clearChat() }.buttonStyle(.borderless)
            }
            ForEach(Array(assistant.history.enumerated()), id: \.offset) { _, message in
                if message.role == .user {
                    Text(message.text).padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.tint.opacity(0.2), in: .rect(cornerRadius: 10))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    MarkdownText(message.text)
                }
            }
            if assistant.isBusy, assistant.running == nil {
                if assistant.reply.isEmpty { ProgressView().controlSize(.small) } else { MarkdownText(assistant.reply) }
            }
        }
    }

    private var input: some View {
        HStack {
            TextField("Ask about this transcript", text: $question, axis: .vertical).lineLimit(1...5).onSubmit(ask)
                .textFieldStyle(.roundedBorder)
            if assistant.isBusy {
                Button("Stop", systemImage: "stop.circle.fill") { assistant.stop() }
            } else {
                Button("Send", systemImage: "arrow.up.circle.fill", action: ask).disabled(!isReady || question.isEmpty)
            }
        }
        .labelStyle(.iconOnly).buttonStyle(.borderless)
        .padding(10)
    }

    private func ask() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isReady, !text.isEmpty else { return }
        question = ""
        assistant.ask(text, about: detail, preferences: model.preferences)
    }
}

/// Says where the transcript will be sent, and lets the user change it.
private struct Destination: View {
    @Bindable var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Send to", selection: $preferences.aiProvider) {
                ForEach(Preferences.AIProvider.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            if let problem = preferences.problem(with: preferences.aiProvider) {
                Label(problem, systemImage: "exclamationmark.triangle")
                SettingsLink { Text("Open Settings…") }.buttonStyle(.link)
            } else {
                Text(preferences.aiProvider == .bedrock
                    ? "The transcript's text goes to \(preferences.destination(of: .bedrock))." : "Stays on this Mac, with \(preferences.ollamaModel).")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Markdown as models write it: headings, bullets and inline styles.
private struct MarkdownText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(attributed).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var attributed: AttributedString {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            if let heading = line.wholeMatch(of: /#{1,6}\s+(.*)/) { return "**\(heading.1.replacing("**", with: ""))**" }
            if let bullet = line.wholeMatch(of: /(\s*)[-*]\s+(.*)/) { return "\(bullet.1)•\u{00A0}\(bullet.2)" }
            return String(line)
        }
        let joined = lines.joined(separator: "\n")
        return (try? AttributedString(markdown: joined, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(joined)
    }
}
