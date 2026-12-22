import AWSBedrockRuntime
import AWSSDKIdentity
import ClientRuntime
import Foundation
import SmithyHTTPAPI
import SmithyIdentity
import Synchronization

public struct BedrockProvider: LLMProvider {
    let profile: String
    let region: String
    let modelID: String
    let credentials: any AWSCredentialIdentityResolver
    let httpClient: any HTTPClient

    public init(profile: String, region: String, modelID: String) {
        self.init(
            profile: profile, region: region, modelID: modelID,
            credentials: ProfileAWSCredentialIdentityResolver(profileName: profile),
            // A long transcript can take a while to read before the first word comes back.
            httpClient: URLSessionHTTPClient(
                httpClientConfiguration: HttpClientConfiguration(connectTimeout: 300, socketTimeout: 300)
            )
        )
    }

    init(
        profile: String, region: String, modelID: String,
        credentials: any AWSCredentialIdentityResolver, httpClient: any HTTPClient
    ) {
        self.profile = profile
        self.region = region
        self.modelID = modelID
        self.credentials = credentials
        self.httpClient = httpClient
    }

    public func stream(system: String, messages: [ChatMessage]) -> AsyncThrowingStream<String, any Error> {
        textStream { continuation in
            let stoppable = StoppableHTTPClient(base: httpClient)
            do {
                try await withTaskCancellationHandler {
                    let client = try await BedrockRuntimeClient(config: BedrockRuntimeClient.BedrockRuntimeClientConfig(
                        awsCredentialIdentityResolver: credentials, region: region, httpClientEngine: stoppable
                    ))
                    let output = try await client.converseStream(input: ConverseStreamInput(
                        messages: messages.map { .init(content: [.text($0.text)], role: $0.role == .user ? .user : .assistant) },
                        modelId: modelID,
                        system: [.text(system)]
                    ))
                    var stopReason: BedrockRuntimeClientTypes.StopReason?
                    if let events = output.stream {
                        for try await event in events {
                            switch event {
                            case .contentblockdelta(let block):
                                if case .text(let text) = block.delta { continuation.yield(text) }
                            case .messagestop(let stop):
                                stopReason = stop.stopReason
                            default:
                                break
                            }
                        }
                    }
                    try Task.checkCancellation()
                    try Self.check(stopReason)
                } onCancel: {
                    stoppable.stop()
                }
            } catch {
                throw Self.aiError(from: error, profile: profile)
            }
        }
    }

    static func check(_ stopReason: BedrockRuntimeClientTypes.StopReason?) throws {
        switch stopReason {
        case .endTurn, .stopSequence:
            break
        case .maxTokens, .modelContextWindowExceeded:
            throw AIError.responseTruncated
        case .contentFiltered, .guardrailIntervened:
            throw AIError.other("Bedrock's content filter stopped the reply.")
        case let reason?:
            throw AIError.other("The model stopped before finishing its reply (\(reason.rawValue)).")
        case nil:
            throw AIError.other("The connection to Bedrock closed before the reply was finished.")
        }
    }

    static func aiError(from error: any Error, profile: String) -> any Error {
        switch error {
        case is AIError, is CancellationError:
            return error
        case is NonRecoverableCredentialError:
            return AIError.signInExpired(profile: profile)
        case AWSCredentialIdentityResolverError.failedToResolveAWSCredentials(let message):
            if message.contains("doesn't exist") {
                return AIError.other("There is no AWS profile named \(profile).")
            }
            // The SDK hides the cause, which may be a missing sign-in or just being offline.
            return AIError.other(
                "Couldn't get AWS credentials for the profile \(profile). Check your connection, or sign in with "
                    + "`aws sso login --profile \(profile)`."
            )
        case let error as any ServiceError:
            // Errors sent inside the stream carry their message in `properties` instead.
            let message = error.message ?? (error as? ValidationException)?.properties.message
            switch error.typeName {
            case "ExpiredTokenException", "ExpiredToken", "UnrecognizedClientException", "InvalidClientTokenId":
                return AIError.signInExpired(profile: profile)
            case "AccessDeniedException":
                return AIError.accessDenied(message ?? "no permission to use this model.")
            case "ThrottlingException", "ServiceQuotaExceededException":
                return AIError.other("Bedrock is limiting requests right now. Wait a moment, then try again.")
            case let type:
                return AIError.other("Bedrock: \(message ?? type ?? "unknown error")")
            }
        case let error as URLError:
            return AIError.other("Couldn't reach Bedrock: \(error.localizedDescription)")
        default:
            return AIError.other("Bedrock: \(error)")
        }
    }
}

/// The SDK ignores task cancellation and would download, and bill for, the whole reply. Closing the response body makes
/// its HTTP client cancel the request when the next data arrives.
final class StoppableHTTPClient: HTTPClient {
    private struct State {
        var isStopped = false
        var stop: (@Sendable () -> Void)?
    }

    private let base: any HTTPClient
    private let state = Mutex(State())

    init(base: any HTTPClient) {
        self.base = base
    }

    func send(request: HTTPRequest) async throws -> HTTPResponse {
        try Task.checkCancellation()
        let response = try await base.send(request: request)
        if case .stream(let body) = response.body {
            let isStopped = state.withLock {
                $0.stop = { body.close() }
                return $0.isStopped
            }
            if isStopped { body.close() }
        }
        return response
    }

    func stop() {
        let stop = state.withLock {
            $0.isStopped = true
            return $0.stop
        }
        stop?()
    }
}
