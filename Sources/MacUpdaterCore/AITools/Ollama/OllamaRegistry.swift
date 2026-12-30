import CryptoKit
import Foundation

/// Asks Ollama's public registry what a tag holds now. It downloads no layer and sends no credentials.
public struct OllamaRegistry: Sendable {
    enum Answer: Equatable, Sendable {
        case holds(Manifest)
        /// The registry says that it has no such tag.
        case gone
        /// Another registry, or no usable answer.
        case unknown
    }

    struct Manifest: Equatable, Sendable {
        /// The digest `/api/tags` gives a model with this manifest.
        let digest: String
        /// Everything a download may fetch; a layer already on this Mac is not left out.
        let layers: [OllamaTransferCost.Layer]
    }

    private static let manifestType = "application/vnd.docker.distribution.manifest.v2+json"
    private static let manifestByteLimit = 1_048_576

    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport = Self.anonymousTransport()) {
        self.transport = transport
    }

    public static func anonymousTransport() -> any HTTPTransport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        return OllamaModelTransport(configuration: configuration, byteLimit: manifestByteLimit)
    }

    /// Throws only on cancellation.
    func manifest(of model: String) async throws -> Answer {
        guard let url = Self.manifestURL(of: model) else { return .unknown }
        var request = URLRequest(url: url)
        request.setValue(Self.manifestType, forHTTPHeaderField: "Accept")
        do {
            let (body, response) = try await transport.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: return Self.manifest(in: body).map(Answer.holds) ?? Self.unknown("unreadable manifest")
            case 404: return .gone
            case let status: return Self.unknown("status \(status ?? 0)")
            }
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            let failure = error as NSError
            return Self.unknown("\(failure.domain), code \(failure.code)")
        }
    }

    /// `nil` unless the name has the plain form `model:tag` or `namespace/model:tag`. A dot is refused
    /// in the namespace, because there it would be the host of another registry.
    ///
    /// The host is fixed here and not in `endpoints.json`: it is the one built into Ollama, and an
    /// answer of any other would be compared with the wrong model.
    static func manifestURL(of model: String) -> URL? {
        let form = /(?:([A-Za-z0-9_][A-Za-z0-9_-]{0,79})\/)?([A-Za-z0-9_][A-Za-z0-9._-]{0,79}):([A-Za-z0-9_][A-Za-z0-9._-]{0,79})/
        guard let parts = model.wholeMatch(of: form) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "registry.ollama.ai"
        components.path = "/v2/\(parts.1 ?? "library")/\(parts.2)/manifests/\(parts.3)"
        return components.url
    }

    private static func manifest(in body: Data) -> Manifest? {
        guard let content = try? JSONDecoder().decode(Content.self, from: body), !content.layers.isEmpty else { return nil }
        let digest = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        return Manifest(digest: digest, layers: (content.layers + [content.config]).map {
            OllamaTransferCost.Layer(digest: $0.digest, bytes: $0.size)
        })
    }

    private static func unknown(_ why: String) -> Answer {
        WegaLog.warning(.network, "Ollama registry gave no usable answer: \(why)")
        return .unknown
    }

    private struct Content: Decodable {
        let config: Blob
        let layers: [Blob]
    }

    /// An unreadable size leaves the transfer unknown and the digest usable.
    private struct Blob: Decodable {
        let digest: String
        let size: Int64?

        private enum Key: String, CodingKey {
            case digest, size
        }

        init(from decoder: any Decoder) throws {
            let blob = try decoder.container(keyedBy: Key.self)
            digest = try blob.decode(String.self, forKey: .digest)
            size = try? blob.decode(Int64.self, forKey: .size)
        }
    }
}
