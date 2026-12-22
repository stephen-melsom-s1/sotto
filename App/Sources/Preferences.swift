import AppKit
import SottoAI

/// What the user chose in Settings, kept in the app's defaults.
@Observable final class Preferences {
    enum DictationKey: String, CaseIterable, Identifiable {
        case rightOption, rightCommand, function

        var id: Self { self }

        var name: String {
            switch self {
            case .rightOption: "Right Option ⌥"
            case .rightCommand: "Right Command ⌘"
            case .function: "Globe 🌐"
            }
        }

        var keyCode: UInt16 {
            switch self {
            case .rightOption: 61
            case .rightCommand: 54
            case .function: 63
            }
        }

        /// The flag that is set while this key is down. The left and right keys share the public flags, so use
        /// the device-specific ones.
        var flag: UInt {
            switch self {
            case .rightOption: UInt(NX_DEVICERALTKEYMASK)
            case .rightCommand: UInt(NX_DEVICERCMDKEYMASK)
            case .function: NSEvent.ModifierFlags.function.rawValue
            }
        }
    }

    private static let defaults = UserDefaults.standard

    var dictationEnabled = defaults.bool(forKey: "dictationEnabled") {
        didSet { Self.defaults.set(dictationEnabled, forKey: "dictationEnabled") }
    }
    var dictationKey = defaults.string(forKey: "dictationKey").flatMap(DictationKey.init) ?? .rightOption {
        didSet { Self.defaults.set(dictationKey.rawValue, forKey: "dictationKey") }
    }
    var removesFillerWords = defaults.object(forKey: "removesFillerWords") as? Bool ?? true {
        didSet { Self.defaults.set(removesFillerWords, forKey: "removesFillerWords") }
    }

    // MARK: - AI

    enum AIProvider: String, CaseIterable, Identifiable {
        case bedrock, ollama

        var id: Self { self }
        var name: String { self == .bedrock ? "Amazon Bedrock" : "Ollama" }
    }

    var aiProvider = defaults.string(forKey: "aiProvider").flatMap(AIProvider.init) ?? .bedrock {
        didSet { Self.defaults.set(aiProvider.rawValue, forKey: "aiProvider") }
    }
    /// Empty until the user picks one: Sotto never guesses which AWS account to use.
    var awsProfile = defaults.string(forKey: "awsProfile") ?? "" {
        didSet { Self.defaults.set(awsProfile, forKey: "awsProfile") }
    }
    var awsRegion = defaults.string(forKey: "awsRegion") ?? "us-west-2" {
        didSet { Self.defaults.set(awsRegion, forKey: "awsRegion") }
    }
    var bedrockModel = defaults.string(forKey: "bedrockModel") ?? "us.anthropic.claude-sonnet-5-6" {
        didSet { Self.defaults.set(bedrockModel, forKey: "bedrockModel") }
    }
    var ollamaModel = defaults.string(forKey: "ollamaModel") ?? "" {
        didSet { Self.defaults.set(ollamaModel, forKey: "ollamaModel") }
    }
    /// Not in Settings; for another port: `defaults write com.stephenmelsom.sotto ollamaURL http://localhost:…`.
    /// Other machines are ignored, because Settings promises that Ollama keeps text on this Mac.
    let ollamaURL = defaults.string(forKey: "ollamaURL").flatMap(URL.init).flatMap {
        ["localhost", "127.0.0.1"].contains($0.host()) ? $0 : nil
    } ?? OllamaProvider.defaultBaseURL
    var customPrompts = defaults.data(forKey: "customPrompts").flatMap { try? JSONDecoder().decode([PromptTemplate].self, from: $0) } ?? [] {
        didSet { Self.defaults.set(try? JSONEncoder().encode(customPrompts), forKey: "customPrompts") }
    }
    /// Separate from `aiProvider`, so picking Bedrock for one transcript never starts sending dictation there.
    var dictationCleanup = defaults.string(forKey: "dictationCleanup").flatMap(AIProvider.init) {
        didSet { Self.defaults.set(dictationCleanup?.rawValue, forKey: "dictationCleanup") }
    }

    /// What is missing before `provider` can be used.
    func problem(with provider: AIProvider) -> String? {
        switch provider {
        case .bedrock where awsProfile.isEmpty: "Choose an AWS profile first."
        case .bedrock where awsRegion.isEmpty || bedrockModel.isEmpty: "Enter a region and a model first."
        case .ollama where ollamaModel.isEmpty: "Choose an Ollama model first."
        default: nil
        }
    }

    /// Where text is sent, in words.
    func destination(of provider: AIProvider) -> String {
        provider == .bedrock ? "Bedrock · \(bedrockModel) · \(awsProfile), \(awsRegion)" : "Ollama · \(ollamaModel)"
    }

    func makeProvider(_ provider: AIProvider) throws -> any LLMProvider {
        if let problem = problem(with: provider) { throw AIError.other(problem) }
        switch provider {
        case .bedrock: return BedrockProvider(profile: awsProfile, region: awsRegion, modelID: bedrockModel)
        case .ollama: return OllamaProvider(model: ollamaModel, baseURL: ollamaURL)
        }
    }

    func assistant() throws -> TranscriptAssistant {
        // About three characters per token, leaving room for the reply: Ollama gets a 32k-token window, Bedrock's
        // models have at least 200k.
        TranscriptAssistant(provider: try makeProvider(aiProvider), characterLimit: aiProvider == .bedrock ? 450_000 : 75_000)
    }
}
