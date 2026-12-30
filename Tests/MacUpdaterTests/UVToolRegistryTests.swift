import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Newest release on PyPI", .serialized)
struct UVToolRegistryTests {
    private func newest(_ index: any HTTPTransport) async throws -> UVToolRelease? {
        try await UVToolRegistry(transport: index).newest(of: #require(UVToolName("docs-tool")))
    }

    @Test func withdrawnUnfinishedAndEmptyReleasesAreSkipped() async throws {
        let index = UVToolIndex([
            "1.9": [.init()], "1.10": [.init(yanked: true), .init()], "1.11": [.init(yanked: true)],
            "2.0rc1": [.init()], "2.0.dev1": [.init()], "3.0": [], "broken": [.init()],
        ])
        #expect(try await newest(index)?.version.text == "1.10")
        #expect(try await newest(UVToolIndex(["2.0rc1": [.init()]])) == nil)
    }

    @Test func aWithdrawnWheelDoesNotCount() async throws {
        let release = try await newest(UVToolIndex(["1.1": [.init(yanked: true), .init(name: "docs_tool-1.1.tar.gz")]]))
        let python = UVToolInterpreter(version: try #require(UVToolVersion("3.12.4")), architecture: .arm64, macOS: 26)
        #expect(release?.version.text == "1.1")
        #expect(release?.hasWheel(for: python) == false)
    }

    @Test func onlyTheNameIsSent() async throws {
        let index = UVToolIndex()
        _ = try await newest(index)
        let request = try #require(index.requests.first)
        #expect(request.url?.absoluteString == "https://pypi.org/pypi/docs-tool/json")
        #expect(request.allHTTPHeaderFields == ["Accept": "application/json"])
        #expect(!request.httpShouldHandleCookies)
    }

    @Test(arguments: [
        ("{}", 200), ("not json", 200), ("{\"message\":\"Not Found\"}", 404), ("", 302), ("", 503),
        ("{\"info\":{\"name\":\"another-tool\"},\"releases\":{}}", 200),
    ])
    func anAnswerThatSaysNothingIsUnreadable(body: String, status: Int) async throws {
        await #expect(throws: AIToolsChangeBlock.unreadable) { try await newest(UVToolIndex { (body, status) }) }
    }

    @Test func aMissingConnectionIsToldApartFromACancellation() async {
        await #expect(throws: AIToolsChangeBlock.offline) { try await newest(UVToolIndex { throw URLError(.notConnectedToInternet) }) }
        await #expect(throws: AIToolsChangeBlock.offline) { try await newest(UVToolIndex { throw URLError(.timedOut) }) }
        await #expect(throws: CancellationError.self) { try await newest(UVToolIndex { throw URLError(.cancelled) }) }
    }

    /// A proxy that cannot be reached fails in CFNetwork's own domain, not as a `URLError`.
    @Test func aFailureOfTheConnectionInAnotherFormIsAMissingConnectionToo() async {
        await #expect(throws: AIToolsChangeBlock.offline) {
            try await newest(UVToolIndex { throw NSError(domain: "kCFErrorDomainCFNetwork", code: 310) })
        }
        await #expect(throws: CancellationError.self) { try await newest(UVToolIndex { throw CancellationError() }) }
    }

    // MARK: - The transport

    @Test func aRedirectIsNotFollowed() async throws {
        StubPyPIProtocol.reset(redirect: "https://elsewhere.invalid/", body: "")
        await #expect(throws: AIToolsChangeBlock.unreadable) { try await newest(transport(byteLimit: 1_024)) }
        #expect(StubPyPIProtocol.hosts == ["pypi.org"])
    }

    @Test func anAnswerOverTheLimitIsRefused() async throws {
        StubPyPIProtocol.reset(redirect: nil, body: "{\"info\":{\"name\":\"docs-tool\"},\"releases\":{}}")
        #expect(try await newest(transport(byteLimit: 1_024)) == nil)
        await #expect(throws: AIToolsChangeBlock.unreadable) { try await newest(transport(byteLimit: 8)) }
    }

    private func transport(byteLimit: Int) -> UVToolRegistryTransport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubPyPIProtocol.self]
        return UVToolRegistryTransport(configuration: configuration, byteLimit: byteLimit)
    }
}

/// Answers inside the session, so no test opens a connection.
private final class StubPyPIProtocol: URLProtocol {
    private struct Script {
        var redirect: String?
        var body = ""
        var hosts: [String] = []
    }

    private static let state = Mutex(Script())

    static var hosts: [String] { state.withLock { $0.hosts } }

    static func reset(redirect: String?, body: String) {
        state.withLock { $0 = Script(redirect: redirect, body: body) }
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let (redirect, body) = Self.state.withLock { state in
            state.hosts.append(url.host() ?? "")
            return (state.redirect, state.body)
        }
        let headers = redirect.map { ["Location": $0] }
        guard let response = HTTPURLResponse(url: url, statusCode: redirect == nil ? 200 : 302, httpVersion: nil, headerFields: headers)
        else { return }
        if let next = redirect.flatMap(URL.init(string:)) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: next), redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
