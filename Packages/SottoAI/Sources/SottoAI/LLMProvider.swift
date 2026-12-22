public struct ChatMessage: Codable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable {
        case user, assistant
    }

    public var role: Role
    public var text: String

    public init(role: Role, text: String) {
        self.role = role
        self.text = text
    }
}

public protocol LLMProvider: Sendable {
    /// Yields the reply as it is written. Cancelling the task that reads the stream stops the request.
    func stream(system: String, messages: [ChatMessage]) -> AsyncThrowingStream<String, any Error>
}

/// Runs `body` in a task that is cancelled when the reader stops reading.
func textStream(
    _ body: @escaping @Sendable (AsyncThrowingStream<String, any Error>.Continuation) async throws -> Void
) -> AsyncThrowingStream<String, any Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                try await body(continuation)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}
