import Foundation

public enum AIError: LocalizedError, Equatable {
    case signInExpired(profile: String)
    case ollamaNotRunning
    case modelMissing(String)
    case accessDenied(String)
    case transcriptTooLong(characters: Int, limit: Int)
    /// Thrown after the partial text has been yielded.
    case responseTruncated
    case other(String)

    public var errorDescription: String? {
        switch self {
        case .signInExpired(let profile):
            "Your AWS sign-in has expired. Run `aws sso login --profile \(profile)` in Terminal, then try again."
        case .ollamaNotRunning:
            "Ollama isn't running. Open the Ollama app or run `ollama serve`, then try again."
        case .modelMissing(let model):
            "Ollama doesn't have the model \(model). Run `ollama pull \(model)` in Terminal to download it."
        case .accessDenied(let message):
            "AWS denied access: \(message)"
        case .transcriptTooLong(let characters, let limit):
            "This transcript is too long for the model: \(characters.formatted()) characters, and the limit is \(limit.formatted())."
        case .responseTruncated:
            "The reply was cut off because it reached the model's length limit."
        case .other(let message):
            message
        }
    }
}
