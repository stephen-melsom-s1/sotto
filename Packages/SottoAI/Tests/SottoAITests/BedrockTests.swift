import AWSBedrockRuntime
import AWSSDKIdentity
import ClientRuntime
import Foundation
import SmithyHTTPAPI
import SmithyIdentity
import SmithyStreams
import Synchronization
import Testing
import zlib
@testable import SottoAI

/// Stands in for the network: returns a prepared response and records the request.
final class FakeHTTPClient: HTTPClient {
    let response: HTTPResponse
    let requests = Mutex<[HTTPRequest]>([])

    init(_ response: HTTPResponse) { self.response = response }

    func send(request: HTTPRequest) async throws -> HTTPResponse {
        requests.withLock { $0.append(request) }
        return response
    }
}

/// Encodes one message in AWS's binary event stream format.
func frame(_ type: String, _ json: String, exception: Bool = false) -> Data {
    func bigEndian<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }
    func checksum(_ data: Data) -> Data {
        bigEndian(UInt32(data.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count)) }))
    }
    var headers = Data()
    for (name, value) in [
        (":message-type", exception ? "exception" : "event"),
        (exception ? ":exception-type" : ":event-type", type),
        (":content-type", "application/json"),
    ] {
        headers += bigEndian(UInt8(name.utf8.count)) + Data(name.utf8)
        headers += bigEndian(UInt8(7)) + bigEndian(UInt16(value.utf8.count)) + Data(value.utf8)
    }
    let payload = Data(json.utf8)
    var message = bigEndian(UInt32(16 + headers.count + payload.count)) + bigEndian(UInt32(headers.count))
    message += checksum(message)
    message += headers + payload
    return message + checksum(message)
}

func delta(_ text: String) -> Data {
    frame("contentBlockDelta", #"{"contentBlockIndex":0,"delta":{"text":"\#(text)"}}"#)
}

struct BedrockTests {
    let question = [ChatMessage(role: .user, text: "Hi")]

    func provider(_ client: FakeHTTPClient, credentials: (any AWSCredentialIdentityResolver)? = nil) -> BedrockProvider {
        BedrockProvider(
            profile: "work", region: "us-west-2", modelID: "test.model",
            credentials: credentials
                ?? StaticAWSCredentialIdentityResolver(AWSCredentialIdentity(accessKey: "test", secret: "test")),
            httpClient: client
        )
    }

    func client(_ frames: Data...) -> FakeHTTPClient {
        FakeHTTPClient(HTTPResponse(
            headers: Headers(["Content-Type": "application/vnd.amazon.eventstream"]),
            body: .stream(BufferedStream(data: frames.reduce(Data(), +), isClosed: true)), statusCode: .ok
        ))
    }

    func failure(_ status: HTTPStatusCode, _ type: String, _ message: String) -> FakeHTTPClient {
        FakeHTTPClient(HTTPResponse(
            headers: Headers(["Content-Type": "application/json", "X-Amzn-ErrorType": type]),
            body: .data(Data(#"{"message":"\#(message)"}"#.utf8)), statusCode: status
        ))
    }

    @Test func `streams text and sends the prompt`() async throws {
        let client = client(delta("Hel"), delta("lo"), frame("messageStop", #"{"stopReason":"end_turn"}"#))
        #expect(try await collect(provider(client).stream(system: "S", messages: question)) == "Hello")
        let request = try #require(client.requests.withLock { $0.first })
        #expect(request.destination.host == "bedrock-runtime.us-west-2.amazonaws.com")
        #expect(request.destination.path.contains("test.model/converse-stream"))
    }

    @Test func `a reply cut off by the length limit fails after its text`() async {
        let client = client(delta("Hel"), frame("messageStop", #"{"stopReason":"max_tokens"}"#))
        var text = ""
        await #expect(throws: AIError.responseTruncated) {
            for try await delta in provider(client).stream(system: "S", messages: question) { text += delta }
        }
        #expect(text == "Hel")
    }

    @Test func `a stream that ends early or fails is an error`() async {
        await #expect(throws: AIError.other("The connection to Bedrock closed before the reply was finished.")) {
            try await collect(provider(client(delta("Hel"))).stream(system: "S", messages: question))
        }
        let invalid = client(delta("Hel"), frame("validationException", #"{"message":"too long"}"#, exception: true))
        await #expect(throws: AIError.other("Bedrock: too long")) {
            try await collect(provider(invalid).stream(system: "S", messages: question))
        }
    }

    @Test func `maps HTTP errors`() async {
        await #expect(throws: AIError.accessDenied("no model access")) {
            let client = failure(.forbidden, "AccessDeniedException", "no model access")
            return try await collect(provider(client).stream(system: "S", messages: question))
        }
        await #expect(throws: AIError.signInExpired(profile: "work")) {
            let client = failure(.forbidden, "ExpiredTokenException", "The security token is expired")
            return try await collect(provider(client).stream(system: "S", messages: question))
        }
        await #expect(throws: AIError.other("Bedrock: bad model ID")) {
            let client = failure(.badRequest, "ValidationException", "bad model ID")
            return try await collect(provider(client).stream(system: "S", messages: question))
        }
    }

    @Test func `explains credential errors`() async {
        let client = client()
        await #expect(throws: AIError.other("There is no AWS profile named work.")) {
            let missing = ProfileAWSCredentialIdentityResolver(
                profileName: "work", configFilePath: "/dev/null", credentialsFilePath: "/dev/null"
            )
            return try await collect(provider(client, credentials: missing).stream(system: "S", messages: question))
        }
        #expect(client.requests.withLock { $0.isEmpty })
    }

    @Test func `an SSO profile that was never signed in asks for sign-in`() async throws {
        let config = URL.temporaryDirectory.appending(path: "sotto-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: config) }
        // No token is cached for this made-up session, so the SDK fails before contacting AWS.
        let session = "sotto-test-\(UUID().uuidString)"
        try """
            [sso-session \(session)]
            sso_region = us-west-2
            sso_start_url = https://example.invalid
            [profile work]
            sso_session = \(session)
            sso_account_id = 000000000000
            sso_role_name = none
            """.write(to: config, atomically: true, encoding: .utf8)
        let credentials = ProfileAWSCredentialIdentityResolver(
            profileName: "work", configFilePath: config.path, credentialsFilePath: "/dev/null"
        )
        let error = await #expect(throws: AIError.self) {
            try await collect(provider(client(), credentials: credentials).stream(system: "S", messages: question))
        }
        #expect(error == .signInExpired(profile: "work"))
        #expect(error?.localizedDescription.contains("aws sso login --profile work") == true)
    }

    @Test func `cancelling closes the response body`() async throws {
        let body = BufferedStream(data: delta("Hel"))
        let client = FakeHTTPClient(HTTPResponse(
            headers: Headers(["Content-Type": "application/vnd.amazon.eventstream"]), body: .stream(body), statusCode: .ok
        ))
        let received = Mutex("")
        let stream = provider(client).stream(system: "S", messages: question)
        let reader = Task {
            for try await delta in stream { received.withLock { $0 += delta } }
        }
        try await waitUntil { received.withLock { $0 == "Hel" } }
        #expect(!body.isClosed)
        reader.cancel()
        try await waitUntil { body.isClosed }
    }
    @Test func `closing the response body makes the SDK's HTTP client disconnect`() async throws {
        let server = try StubServer(body: "data", endless: true)
        let url = try await server.start()
        let client = StoppableHTTPClient(base: URLSessionHTTPClient(httpClientConfiguration: HttpClientConfiguration()))
        let request = HTTPRequestBuilder()
            .withProtocol(.http).withHost("127.0.0.1").withPort(UInt16(url.port!)).withPath("/").withMethod(.get).build()
        _ = try await client.send(request: request)
        #expect(!server.clientClosed.withLock { $0 })
        client.stop()
        try await waitUntil { server.clientClosed.withLock { $0 } }
    }
}
