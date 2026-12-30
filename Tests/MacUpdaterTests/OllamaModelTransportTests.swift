import Foundation
import MacUpdaterCore
import Synchronization
import Testing

@Suite("The transport to the local Ollama server", .serialized)
struct OllamaModelTransportTests {

    @Test func refusesARedirectWithoutConnectingToItsTarget() async throws {
        StubOllamaModelProtocol.reset(.redirect(to: "http://elsewhere.invalid/api/tags"))

        let listing = try await OllamaModelLister(transport: transport()).list()

        #expect(listing == .failed(.redirected))
        #expect(StubOllamaModelProtocol.requestedHosts == ["127.0.0.1"])
    }

    @Test(arguments: [(16, true), (17, false)])
    func readsNoMoreThanItsLimit(bytes: Int, accepted: Bool) async throws {
        StubOllamaModelProtocol.reset(.answer(Data(repeating: 32, count: bytes)))
        let request = URLRequest(url: try #require(URL(string: "http://127.0.0.1:11434/api/tags")))

        do {
            let (data, _) = try await transport(byteLimit: 16).data(for: request)
            #expect(accepted)
            #expect(data.count == bytes)
        } catch let failure as OllamaModelTransport.Failure {
            #expect(!accepted)
            #expect(failure == .answerTooLarge)
        }
    }

    @Test func anOversizedAnswerIsNotAList() async throws {
        StubOllamaModelProtocol.reset(.answer(Data(#"{"models":[]}"#.utf8)))

        let listing = try await OllamaModelLister(transport: transport(byteLimit: 4)).list()

        #expect(listing == .failed(.answerTooLarge))
    }

    private func transport(byteLimit: Int = 1_024) -> OllamaModelTransport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubOllamaModelProtocol.self]
        return OllamaModelTransport(configuration: configuration, byteLimit: byteLimit)
    }
}

/// Answers inside the session, so no test opens a connection.
private final class StubOllamaModelProtocol: URLProtocol {
    enum Script: Sendable {
        case answer(Data)
        case redirect(to: String)
    }

    private static let state = Mutex<(script: Script, hosts: [String])>((.answer(Data()), []))

    static var requestedHosts: [String] { state.withLock { $0.hosts } }

    static func reset(_ script: Script) {
        state.withLock { $0 = (script, []) }
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let script = Self.state.withLock { state in
            state.hosts.append(url.host() ?? "")
            return state.script
        }
        switch script {
        case .answer(let data):
            respond(url: url, status: 200, data: data)
        case .redirect(let target):
            guard let next = URL(string: target),
                  let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": target])
            else { return }
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: next), redirectResponse: response)
            respond(url: url, status: 302, data: Data())
        }
    }

    private func respond(url: URL, status: Int, data: Data) {
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
