import Foundation

/// The newest stable release of a package.
struct UVToolRelease: Equatable, Sendable {
    let version: UVToolVersion
    fileprivate let files: [UVToolRegistry.File]

    /// Whether uv can install it as it is. Without such a wheel uv would build it, which runs the
    /// package's own code.
    func hasWheel(for interpreter: UVToolInterpreter) -> Bool {
        files.contains { interpreter.canUse(wheel: $0.filename) && interpreter.meets($0.requiresPython) }
    }
}

/// Asks PyPI's public JSON API which releases a package has.
struct UVToolRegistry: Sendable {
    fileprivate struct File: Decodable, Equatable, Sendable {
        let filename: String
        let requiresPython: String?
        let yanked: Bool

        private enum CodingKeys: String, CodingKey {
            case filename, yanked
            case requiresPython = "requires_python"
        }
    }

    private struct Answer: Decodable {
        struct Info: Decodable { let name: String }

        let info: Info
        let releases: [String: [File]]
    }

    private let transport: any HTTPTransport

    init(transport: any HTTPTransport) {
        self.transport = transport
    }

    /// `nil` when the package has no stable release that was not withdrawn. Throws `.offline` or
    /// `.unreadable` when PyPI gave no usable answer, and on cancellation.
    func newest(of name: UVToolName) async throws -> UVToolRelease? {
        guard let url = Self.address(of: name) else { throw AIToolsChangeBlock.unreadable }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch is UVToolRegistryTransport.AnswerTooLarge {
            throw Self.failed("answer too large", .unreadable)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            // A proxy that cannot be reached fails in CFNetwork's own domain, not as a `URLError`.
            let nsError = error as NSError
            throw Self.failed("no connection, \(nsError.domain), code \(nsError.code)", .offline)
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Self.failed("unexpected answer", .unreadable)
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              UVToolName(normalising: answer.info.name) == name
        else { throw Self.failed("unreadable answer", .unreadable) }
        return Self.newest(in: answer.releases)
    }

    private static func newest(in releases: [String: [File]]) -> UVToolRelease? {
        releases.compactMap { text, files -> UVToolRelease? in
            let offered = files.filter { !$0.yanked }
            guard let version = UVToolVersion(text), version.isStable, !offered.isEmpty else { return nil }
            return UVToolRelease(version: version, files: offered)
        }.max { $0.version < $1.version }
    }

    /// Fixed, as the change itself always installs from PyPI: no setting may answer for another place.
    private static func address(of name: UVToolName) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "pypi.org"
        components.path = "/pypi/\(name.text)/json"
        return components.url
    }

    private static func failed(_ what: String, _ block: AIToolsChangeBlock) -> AIToolsChangeBlock {
        WegaLog.warning(.network, "uv tool release check failed: \(what)")
        return block
    }
}
