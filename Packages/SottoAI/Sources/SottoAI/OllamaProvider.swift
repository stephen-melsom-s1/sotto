import Foundation

public struct OllamaProvider: LLMProvider {
    public static let defaultBaseURL = URL(string: "http://localhost:11434")!

    let model: String
    let baseURL: URL
    let contextTokens: Int

    /// `contextTokens` has to hold the prompt and the reply. Larger values use more memory.
    public init(model: String, baseURL: URL = Self.defaultBaseURL, contextTokens: Int = 32768) {
        self.model = model
        self.baseURL = baseURL
        self.contextTokens = contextTokens
    }

    public func stream(system: String, messages: [ChatMessage]) -> AsyncThrowingStream<String, any Error> {
        textStream { continuation in
            var request = URLRequest(url: baseURL.appending(path: "api/chat"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(
                ChatRequest(model: model, system: system, messages: messages, contextTokens: contextTokens)
            )
            // Nothing arrives until the model has loaded and read the whole prompt, which can take minutes.
            request.timeoutInterval = 900

            let bytes = try await Self.send(request, model: model)
            do {
                for try await line in bytes.lines {
                    let chunk = try Self.parse(line)
                    if let text = chunk.message?.content, !text.isEmpty { continuation.yield(text) }
                    if chunk.done == true {
                        if chunk.doneReason == "length" { throw AIError.responseTruncated }
                        return
                    }
                }
            } catch let error as URLError {
                throw AIError.other("The connection to Ollama was lost: \(error.localizedDescription)")
            }
            try Task.checkCancellation()
            throw AIError.other("Ollama stopped before finishing its reply.")
        }
    }

    /// Models stored on this Mac. Ollama's cloud models are left out because they would send the transcript away.
    public static func installedModels(baseURL: URL = Self.defaultBaseURL) async throws -> [String] {
        struct Tags: Decodable {
            struct Model: Decodable {
                var name: String
                var remoteHost: String?
                enum CodingKeys: String, CodingKey { case name, remoteHost = "remote_host" }
            }
            var models: [Model]
        }
        let bytes = try await send(URLRequest(url: baseURL.appending(path: "api/tags")), model: nil)
        let tags = try JSONDecoder().decode(Tags.self, from: await bytes.data())
        return tags.models.filter { ($0.remoteHost ?? "").isEmpty }.map(\.name)
    }

    private static func send(_ request: URLRequest, model: String?) async throws -> URLSession.AsyncBytes {
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        } catch let error as URLError where [.cannotConnectToHost, .cannotFindHost].contains(error.code) {
            throw AIError.ollamaNotRunning
        } catch let error as URLError where error.code != .cancelled {
            throw AIError.other("Couldn't reach Ollama: \(error.localizedDescription)")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            if status == 404, let model { throw AIError.modelMissing(model) }
            let failure = try? JSONDecoder().decode(ChatChunk.self, from: await bytes.data())
            throw AIError.other("Ollama: \(failure?.error ?? "HTTP status \(status)")")
        }
        return bytes
    }

    static func parse(_ line: String) throws -> ChatChunk {
        guard let chunk = try? JSONDecoder().decode(ChatChunk.self, from: Data(line.utf8)) else {
            throw AIError.other("Ollama sent a reply Sotto couldn't read.")
        }
        // Once a reply has started, Ollama reports errors in the stream rather than as an HTTP status.
        if let error = chunk.error { throw AIError.other("Ollama: \(error)") }
        return chunk
    }
}

struct ChatChunk: Decodable {
    struct Message: Decodable { var content: String? }
    var message: Message?
    var done: Bool?
    var doneReason: String?
    var error: String?

    enum CodingKeys: String, CodingKey { case message, done, doneReason = "done_reason", error }
}

struct ChatRequest: Encodable {
    struct Message: Encodable { var role, content: String }
    struct Options: Encodable {
        var contextTokens: Int
        enum CodingKeys: String, CodingKey { case contextTokens = "num_ctx" }
    }

    var model: String
    var messages: [Message]
    var options: Options
    var stream = true
    // By default Ollama silently drops text that doesn't fit the context. With these off it reports it instead.
    var truncate = false
    var shift = false

    init(model: String, system: String, messages: [ChatMessage], contextTokens: Int) {
        self.model = model
        self.messages = [Message(role: "system", content: system)]
            + messages.map { Message(role: $0.role.rawValue, content: $0.text) }
        options = Options(contextTokens: contextTokens)
    }
}

private extension URLSession.AsyncBytes {
    func data() async throws -> Data {
        try await reduce(into: Data()) { $0.append($1) }
    }
}
