import Foundation
import MacUpdaterCore
import Synchronization
import Testing

@Suite("The list of Ollama models")
struct OllamaModelListerTests {

    @Test func asksTheLocalServerForItsTags() async throws {
        let transport = StubOllamaModelTransport(body: #"{"models":[]}"#)

        let listing = try await OllamaModelLister(transport: transport).list()

        #expect(listing == .listed([], unreadable: 0))
        #expect(transport.requests.map(\.url?.absoluteString) == ["http://127.0.0.1:11434/api/tags"])
        #expect(transport.requests.map(\.httpMethod) == ["GET"])
    }

    @Test func tellsLocalOwnVariantAndCloudReferenceApart() async throws {
        let body = #"""
        {"models":[
          {"name":"example:7b","size":4700000000,"digest":"aa","details":{"parent_model":"","families":["llama"]}},
          {"name":"mine:latest","size":4700000100,"digest":"bb","details":{"parent_model":"example:7b","families":null}},
          {"name":"example:cloud","size":290,"digest":"cc","remote_model":"example","remote_host":"https://remote.invalid:443",
           "details":{"parent_model":""}}
        ]}
        """#

        let listing = try await OllamaModelLister(transport: StubOllamaModelTransport(body: body)).list()

        #expect(listing == .listed([
            OllamaModel(name: "example:7b", sizeInBytes: 4_700_000_000, digest: "aa", kind: .local),
            OllamaModel(name: "mine:latest", sizeInBytes: 4_700_000_100, digest: "bb", kind: .ownVariant(base: "example:7b")),
            OllamaModel(name: "example:cloud", sizeInBytes: 290, digest: "cc", kind: .cloudReference),
        ], unreadable: 0))
    }

    @Test func anOwnVariantAndACloudReferenceCannotBeDownloadedAgain() {
        func model(_ kind: OllamaModel.Kind) -> OllamaModel {
            OllamaModel(name: "example", sizeInBytes: nil, digest: nil, kind: kind)
        }

        #expect(model(.local).canBeDownloadedAgain)
        #expect(!model(.ownVariant(base: "base")).canBeDownloadedAgain)
        #expect(!model(.cloudReference).canBeDownloadedAgain)
    }

    @Test func keepsAMissingSizeUnknownAndCountsRowsWithoutAName() async throws {
        let body = #"{"models":[{"name":"a"},{"name":"b","size":-1},{"name":"c","size":"big"},{"size":5},{"name":""},7]}"#

        let listing = try await OllamaModelLister(transport: StubOllamaModelTransport(body: body)).list()

        #expect(listing == .listed(["a", "b", "c"].map {
            OllamaModel(name: $0, sizeInBytes: nil, digest: nil, kind: .local)
        }, unreadable: 3))
    }

    @Test(arguments: [
        "http://192.168.1.10:11434", "http://example.invalid:11434", "http://127.0.0.1.example.invalid:11434",
        "http://0.0.0.0:11434", "https://127.0.0.1:11434", "http://user@127.0.0.1:11434",
        "http://127.0.0.1:11434/proxy", "http://127.0.0.1:11434?x=1", "file:///api",
    ])
    func refusesAnAddressThatIsNotThisMacWithoutConnecting(address: String) async throws {
        let transport = StubOllamaModelTransport(body: #"{"models":[]}"#)

        let listing = try await OllamaModelLister(address: URL(string: address), transport: transport).list()

        #expect(listing == .failed(.addressNotLocal))
        #expect(transport.requests.isEmpty)
    }

    @Test(arguments: [
        ("http://localhost:11500", "http://127.0.0.1:11500/api/tags"),
        ("http://[::1]:11434/", "http://[::1]:11434/api/tags"),
    ])
    func acceptsOtherSpellingsOfThisMac(address: String, requested: String) async throws {
        let transport = StubOllamaModelTransport(body: #"{"models":[]}"#)

        let listing = try await OllamaModelLister(address: URL(string: address), transport: transport).list()

        #expect(listing == .listed([], unreadable: 0))
        #expect(transport.requests.map(\.url?.absoluteString) == [requested])
    }

    @Test(arguments: [
        (URLError.Code.cannotConnectToHost, OllamaModelListing.notRunning),
        (.timedOut, .failed(.timedOut)),
        (.networkConnectionLost, .failed(.connectionFailed)),
    ])
    func namesWhyNothingAnswered(code: URLError.Code, expected: OllamaModelListing) async throws {
        let transport = StubOllamaModelTransport(error: URLError(code))

        #expect(try await OllamaModelLister(transport: transport).list() == expected)
        #expect(transport.requests.count == 1)
    }

    @Test(arguments: [
        (302, "", OllamaModelListFailure.redirected),
        (500, "", .unexpectedStatus(500)),
        (200, "<html>", .unreadableAnswer),
        (200, #"{"error":"no"}"#, .unreadableAnswer),
    ])
    func neverReadsAnotherAnswerAsAnEmptyList(status: Int, body: String, failure: OllamaModelListFailure) async throws {
        let transport = StubOllamaModelTransport(status: status, body: body)

        #expect(try await OllamaModelLister(transport: transport).list() == .failed(failure))
    }

    @Test(arguments: [URLError(.cancelled) as any Error, CancellationError()])
    func passesCancellationOn(error: any Error) async {
        let lister = OllamaModelLister(transport: StubOllamaModelTransport(error: error))

        await #expect(throws: CancellationError.self) { try await lister.list() }
        await #expect(throws: CancellationError.self) { try await lister.version() }
    }

    @Test func asksTheSameServerForItsVersion() async throws {
        let transport = StubOllamaModelTransport(body: #"{"version":"0.40.1-rc1"}"#)
        let lister = OllamaModelLister(address: URL(string: "http://127.0.0.1:11500"), transport: transport)

        #expect(try await lister.version() == "0.40.1-rc1")
        #expect(transport.requests.map(\.url?.absoluteString) == ["http://127.0.0.1:11500/api/version"])
        #expect(transport.requests.map(\.httpMethod) == ["GET"])
    }

    @Test(arguments: [
        (200, #"{"version":""}"#), (200, #"{"version":"1.0 <b>"}"#), (200, #"{"version":7}"#), (200, "<html>"),
        (302, #"{"version":"1.0"}"#), (500, #"{"version":"1.0"}"#),
    ])
    func anAnswerThatIsNoVersionStaysUnknown(status: Int, body: String) async throws {
        let transport = StubOllamaModelTransport(status: status, body: body)

        #expect(try await OllamaModelLister(transport: transport).version() == nil)
    }

    @Test func anAddressThatCouldNotBeReadIsNamedAndNothingIsAsked() async throws {
        let transport = StubOllamaModelTransport(body: #"{"models":[]}"#)
        let lister = OllamaModelLister(address: OllamaAddress.unreadable, transport: transport)

        #expect(try await lister.list() == .failed(.addressUnknown))
        #expect(try await lister.version() == nil)
        #expect(transport.requests.isEmpty)
    }

    @Test func aRefusedAddressGetsNoRequestForTheVersion() async throws {
        let transport = StubOllamaModelTransport(body: #"{"version":"1.0"}"#)

        #expect(try await OllamaModelLister(address: nil, transport: transport).version() == nil)
        #expect(transport.requests.isEmpty)
    }
}

private final class StubOllamaModelTransport: HTTPTransport {
    private let status: Int
    private let body: String
    private let error: (any Error)?
    private let sent = Mutex<[URLRequest]>([])

    var requests: [URLRequest] { sent.withLock { $0 } }

    init(status: Int = 200, body: String = "", error: (any Error)? = nil) {
        self.status = status
        self.body = body
        self.error = error
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        sent.withLock { $0.append(request) }
        if let error { throw error }
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        else { throw URLError(.badURL) }
        return (Data(body.utf8), response)
    }
}
