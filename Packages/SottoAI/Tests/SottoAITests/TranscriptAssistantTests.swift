import Synchronization
import Testing
@testable import SottoAI

/// Records requests and answers each with `reply`, in two deltas.
final class FakeProvider: LLMProvider {
    struct Request { var system: String; var messages: [ChatMessage] }
    let requests = Mutex<[Request]>([])
    let reply: @Sendable (Request) throws -> String

    init(reply: @escaping @Sendable (Request) throws -> String) { self.reply = reply }

    func stream(system: String, messages: [ChatMessage]) -> AsyncThrowingStream<String, any Error> {
        let request = Request(system: system, messages: messages)
        requests.withLock { $0.append(request) }
        return textStream { continuation in
            let text = try self.reply(request)
            continuation.yield(String(text.prefix(2)))
            continuation.yield(String(text.dropFirst(2)))
        }
    }
}

func collect(_ stream: AsyncThrowingStream<String, any Error>) async throws -> String {
    try await stream.reduce(into: "") { $0 += $1 }
}

struct TranscriptAssistantTests {
    let template = PromptTemplate(id: "t", name: "T", instructions: "Do the thing.")

    @Test func `a short transcript takes one request`() async throws {
        let provider = FakeProvider { _ in "answer" }
        let assistant = TranscriptAssistant(provider: provider, characterLimit: 100)
        #expect(try await collect(assistant.run(template, transcript: "A: hello")) == "answer")
        let requests = provider.requests.withLock { $0 }
        #expect(requests.count == 1)
        #expect(requests[0].system.contains(TranscriptAssistant.rules))
        #expect(requests[0].system.contains("Do the thing."))
        #expect(requests[0].messages[0].text.contains("A: hello"))
    }

    @Test func `a long transcript is answered from notes on every part`() async throws {
        let provider = FakeProvider { $0.system.contains("Do the thing.") ? "final" : "note" }
        let assistant = TranscriptAssistant(provider: provider, characterLimit: 20)
        let transcript = "A: first line\nB: second line\nA: third line"
        #expect(try await collect(assistant.run(template, transcript: transcript)) == "final")
        let requests = provider.requests.withLock { $0 }
        #expect(requests.count == 4)
        for (request, line) in zip(requests, transcript.split(separator: "\n")) {
            #expect(request.messages[0].text.contains(line))
        }
        #expect(requests[3].messages[0].text.contains("note\n\nnote\n\nnote"))
        #expect(!requests[3].messages[0].text.contains("first line"))
    }

    @Test func `notes that don't shrink stop with an error`() async {
        let provider = FakeProvider { $0.messages[0].text }
        let assistant = TranscriptAssistant(provider: provider, characterLimit: 10)
        await #expect(throws: AIError.transcriptTooLong(characters: 25, limit: 10)) {
            try await collect(assistant.run(template, transcript: String(repeating: "x", count: 25)))
        }
    }

    @Test func `an error while taking notes is passed on`() async {
        let provider = FakeProvider { _ in throw AIError.responseTruncated }
        let assistant = TranscriptAssistant(provider: provider, characterLimit: 5)
        await #expect(throws: AIError.responseTruncated) {
            try await collect(assistant.run(template, transcript: "one\ntwo\nthree"))
        }
        #expect(provider.requests.withLock { $0.count } == 1)
    }

    @Test func `chat puts the transcript before the first question only`() async throws {
        let provider = FakeProvider { _ in "yes" }
        let assistant = TranscriptAssistant(provider: provider, characterLimit: 100)
        let history = [
            ChatMessage(role: .user, text: "Q1"), ChatMessage(role: .assistant, text: "A1"), ChatMessage(role: .user, text: "Q2"),
        ]
        #expect(try await collect(assistant.chat(history: history, transcript: "A: hello")) == "yes")
        let sent = provider.requests.withLock { $0[0].messages }
        #expect(sent[0].text.contains("A: hello"))
        #expect(sent[0].text.hasSuffix("Q1"))
        #expect(Array(sent[1...]) == Array(history[1...]))
    }

    @Test func `chat refuses a transcript over the limit`() async {
        let provider = FakeProvider { _ in "yes" }
        let assistant = TranscriptAssistant(provider: provider, characterLimit: 5)
        await #expect(throws: AIError.transcriptTooLong(characters: 6, limit: 5)) {
            try await collect(assistant.chat(history: [ChatMessage(role: .user, text: "Q")], transcript: "123456"))
        }
        #expect(provider.requests.withLock { $0.isEmpty })
    }

    @Test(arguments: [
        ("a\nb\nc", 3, ["a\nb", "c"]),
        ("abc\nde", 3, ["abc", "de"]),
        ("abcdefg\nh", 3, ["abc", "def", "g\nh"]),
        ("a\n\nb", 10, ["a\n\nb"]),
        ("a\r\nb", 1, ["a", "b"]),
        ("", 3, []),
    ])
    func `splits at line breaks`(text: String, limit: Int, expected: [String]) {
        #expect(TranscriptAssistant.split(text, limit: limit) == expected)
    }
}
