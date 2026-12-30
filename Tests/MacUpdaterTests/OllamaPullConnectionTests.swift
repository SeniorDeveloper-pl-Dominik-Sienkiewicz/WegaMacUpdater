import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("The connection of an Ollama download", .serialized)
struct OllamaPullConnectionTests {
    private func connection(lineLimit: Int = 1_024) -> OllamaPullConnection {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubOllamaPullProtocol.self]
        return OllamaPullConnection(configuration: configuration, lineLimit: lineLimit)
    }

    private func request() throws -> URLRequest {
        URLRequest(url: try #require(URL(string: "http://127.0.0.1:11434/api/pull")))
    }

    @Test func handsOverWholeLinesAndDropsACutOne() async throws {
        StubOllamaPullProtocol.reset(.init(chunks: ["{\"a\"", ":1}\n\n{}\r\n", "{\"cut"]))
        var lines: [String] = []

        let status = try await connection().stream(try request()) { line in
            lines.append(String(decoding: line, as: UTF8.self))
            return true
        }

        #expect(status == 200)
        #expect(lines == ["{\"a\":1}", "{}\r"])
    }

    @Test(arguments: [(16, true), (17, false)])
    func readsNoLineLongerThanItsLimit(length: Int, accepted: Bool) async throws {
        StubOllamaPullProtocol.reset(.init(chunks: [String(repeating: "x", count: length) + "\n"]))
        let limited = connection(lineLimit: 16)

        if accepted {
            #expect(try await limited.stream(try request()) { _ in true } == 200)
        } else {
            await #expect(throws: OllamaPullConnection.Failure.lineTooLong) {
                try await limited.stream(try request()) { _ in true }
            }
        }
    }

    @Test func refusesARedirectWithoutConnectingToItsTarget() async throws {
        StubOllamaPullProtocol.reset(.init(status: 307, redirect: "http://elsewhere.invalid/api/pull"))

        #expect(try await connection().stream(try request()) { _ in true } == 307)
        #expect(StubOllamaPullProtocol.requests.map { $0.url?.host() } == ["127.0.0.1"])
    }

    /// The defaults of a session would end a big model after 7 days, or after a minute of silence.
    @Test func noLimitOfTheSessionEndsALongDownload() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubOllamaPullProtocol.self]
        StubOllamaPullProtocol.reset(.init(chunks: ["{}\n"]))

        _ = try await OllamaPullConnection(configuration: configuration).stream(try request()) { _ in true }

        let month: TimeInterval = 30 * 24 * 3_600
        #expect(configuration.timeoutIntervalForRequest > month)
        #expect(configuration.timeoutIntervalForResource > month)
        #expect(StubOllamaPullProtocol.requests.allSatisfy { $0.timeoutInterval > month })
    }

    @Test func cancellingClosesTheConnection() async throws {
        let (closed, closing) = AsyncStream.makeStream(of: Void.self)
        StubOllamaPullProtocol.reset(.init(chunks: ["{}\n"], staysOpen: true, onStop: { closing.finish() }))
        let (firstLine, arrival) = AsyncStream.makeStream(of: Void.self)
        let connection = connection()
        let request = try request()

        let download = Task {
            try await connection.stream(request) { _ in
                arrival.finish()
                return true
            }
        }
        for await _ in firstLine {}
        download.cancel()

        await #expect(throws: (any Error).self) { try await download.value }
        for await _ in closed {}
        #expect(StubOllamaPullProtocol.requests.count == 1)
    }
}

/// Answers inside the session, so no test opens a connection.
private final class StubOllamaPullProtocol: URLProtocol {
    struct Script: Sendable {
        var status = 200
        var chunks: [String] = []
        var redirect: String?
        var staysOpen = false
        var onStop: @Sendable () -> Void = {}
    }

    private static let state = Mutex<(script: Script, requests: [URLRequest])>((Script(), []))

    static var requests: [URLRequest] { state.withLock { $0.requests } }

    static func reset(_ script: Script) {
        state.withLock { $0 = (script, []) }
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func stopLoading() {
        Self.state.withLock(\.script.onStop)()
    }

    override func startLoading() {
        let request = request
        let script = Self.state.withLock { state in
            state.requests.append(request)
            return state.script
        }
        let headers = ["Content-Type": "application/x-ndjson"].merging(script.redirect.map { ["Location": $0] } ?? [:]) { $1 }
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: script.status, httpVersion: nil, headerFields: headers)
        else { return }
        if let next = script.redirect.flatMap(URL.init) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: next), redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in script.chunks { client?.urlProtocol(self, didLoad: Data(chunk.utf8)) }
        if !script.staysOpen { client?.urlProtocolDidFinishLoading(self) }
    }
}
