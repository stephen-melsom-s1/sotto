import Foundation
import Network
import Synchronization
import Testing
@testable import SottoAI

/// A loopback HTTP server that answers every request with fixed bytes.
final class StubServer: Sendable {
    let listener: NWListener
    let request = Mutex(Data())
    let clientClosed = Mutex(false)
    let head: String
    let body: String
    let endless: Bool

    /// With `endless`, the body is sent over and over, so only the client can end the response.
    init(status: String = "200 OK", body: String, endless: Bool = false) throws {
        head = "HTTP/1.1 \(status)\r\nContent-Type: application/x-ndjson\r\nConnection: close\r\n\r\n"
        self.body = body
        self.endless = endless
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            self?.receive(on: connection)
        }
    }

    deinit { listener.cancel() }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, isComplete, error in
            if let data {
                let isWhole = request.withLock {
                    $0.append(data)
                    return Self.isWhole($0)
                }
                if isWhole { send(head + body, on: connection) }
            }
            if isComplete || error != nil {
                clientClosed.withLock { $0 = true }
            } else {
                receive(on: connection)
            }
        }
    }

    private static func isWhole(_ request: Data) -> Bool {
        let text = String(decoding: request, as: UTF8.self)
        guard let end = text.firstRange(of: "\r\n\r\n") else { return false }
        let length = text.firstMatch(of: /(?i)content-length: (\d+)/).flatMap { Int($0.1) } ?? 0
        return text[end.upperBound...].utf8.count >= length
    }

    private func send(_ text: String, on connection: NWConnection) {
        connection.send(
            content: Data(text.utf8), contentContext: endless ? .defaultMessage : .finalMessage, isComplete: !endless,
            completion: .contentProcessed { [self] error in
                guard endless, error == nil else { return }
                DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(20)) { self.send(self.body, on: connection) }
            }
        )
    }

    func start() async throws -> URL {
        listener.start(queue: .global())
        try await waitUntil { self.listener.port.map { $0.rawValue != 0 } ?? false }
        return URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")!
    }
}

struct TimedOut: Error {}

func waitUntil(_ condition: () -> Bool) async throws {
    for _ in 0..<500 {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    throw TimedOut()
}

struct OllamaTests {
    let question = [ChatMessage(role: .user, text: "Hi")]

    func reply(status: String = "200 OK", body: String) async throws -> String {
        let server = try StubServer(status: status, body: body)
        let url = try await server.start()
        return try await collect(OllamaProvider(model: "m", baseURL: url).stream(system: "S", messages: question))
    }

    @Test func `streams text and sends the prompt`() async throws {
        let server = try StubServer(body: """
            {"message":{"role":"assistant","content":"","thinking":"hmm"},"done":false}
            {"message":{"role":"assistant","content":"Hel"},"done":false}
            {"message":{"role":"assistant","content":"lo"},"done":false}
            {"message":{"role":"assistant","content":""},"done":true,"done_reason":"stop"}

            """)
        let url = try await server.start()
        let provider = OllamaProvider(model: "m", baseURL: url)
        #expect(try await collect(provider.stream(system: "S", messages: question)) == "Hello")

        let request = String(decoding: server.request.withLock { $0 }, as: UTF8.self)
        #expect(request.hasPrefix("POST /api/chat "))
        #expect(request.contains(#""role":"system""#))
        #expect(request.contains(#""truncate":false"#))
        #expect(request.contains(#""num_ctx":32768"#))
    }

    @Test func `a reply cut off by the length limit fails after its text`() async throws {
        let server = try StubServer(body: """
            {"message":{"content":"Hel"},"done":false}
            {"message":{"content":""},"done":true,"done_reason":"length"}

            """)
        let url = try await server.start()
        var text = ""
        await #expect(throws: AIError.responseTruncated) {
            for try await delta in OllamaProvider(model: "m", baseURL: url).stream(system: "", messages: question) {
                text += delta
            }
        }
        #expect(text == "Hel")
    }

    @Test func `reports errors from Ollama`() async {
        await #expect(throws: AIError.modelMissing("m")) {
            try await reply(status: "404 Not Found", body: #"{"error":"model 'm' not found"}"#)
        }
        await #expect(throws: AIError.other("Ollama: out of memory")) {
            try await reply(status: "500 Internal Server Error", body: #"{"error":"out of memory"}"#)
        }
        await #expect(throws: AIError.other("Ollama: it broke")) {
            try await reply(body: #"{"message":{"content":"a"},"done":false}"# + "\n" + #"{"error":"it broke"}"# + "\n")
        }
        await #expect(throws: AIError.other("Ollama stopped before finishing its reply.")) {
            try await reply(body: #"{"message":{"content":"a"},"done":false}"# + "\n")
        }
    }

    @Test func `says when Ollama isn't running`() async throws {
        // Nothing listens on port 1.
        let url = try #require(URL(string: "http://127.0.0.1:1"))
        await #expect(throws: AIError.ollamaNotRunning) {
            try await collect(OllamaProvider(model: "m", baseURL: url).stream(system: "", messages: question))
        }
        await #expect(throws: AIError.ollamaNotRunning) { try await OllamaProvider.installedModels(baseURL: url) }
    }

    @Test func `lists local models only`() async throws {
        let server = try StubServer(body: #"{"models":[{"name":"a:latest"},{"name":"b:cloud","remote_host":"https://ollama.com:443"}]}"#)
        let url = try await server.start()
        #expect(try await OllamaProvider.installedModels(baseURL: url) == ["a:latest"])
    }

    @Test func `cancelling closes the connection`() async throws {
        let server = try StubServer(body: #"{"message":{"content":"Hel"},"done":false}"# + "\n", endless: true)
        let url = try await server.start()
        let received = Mutex("")
        let stream = OllamaProvider(model: "m", baseURL: url).stream(system: "", messages: question)
        let reader = Task {
            for try await delta in stream { received.withLock { $0 += delta } }
        }
        try await waitUntil { received.withLock { $0.hasPrefix("Hel") } }
        #expect(!server.clientClosed.withLock { $0 })
        reader.cancel()
        try await waitUntil { server.clientClosed.withLock { $0 } }
    }

    @Test func `sends the chosen context size`() async throws {
        let server = try StubServer(body: #"{"message":{"content":"a"},"done":true,"done_reason":"stop"}"# + "\n")
        let url = try await server.start()
        let provider = OllamaProvider(model: "m", baseURL: url, contextTokens: 65536)
        _ = try await collect(provider.stream(system: "S", messages: question))
        #expect(String(decoding: server.request.withLock { $0 }, as: UTF8.self).contains(#""options":{"num_ctx":65536}"#))
    }
}
