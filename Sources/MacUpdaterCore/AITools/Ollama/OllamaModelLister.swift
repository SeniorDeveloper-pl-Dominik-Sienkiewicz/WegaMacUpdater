import Foundation

/// Lists the models through `GET /api/tags` of a server on this Mac. Throws only on cancellation.
public struct OllamaModelLister: Sendable {
    /// Ollama's documented address, on the loopback interface.
    public static var defaultAddress: URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = 11434
        return components.url
    }

    private let address: URL?
    private let transport: HTTPTransport

    public init(address: URL? = defaultAddress, transport: HTTPTransport = OllamaModelTransport()) {
        self.address = address
        self.transport = transport
    }

    public func list() async throws -> OllamaModelListing {
        guard let url = tagsURL() else { return Self.failed(.addressNotLocal) }
        do {
            let (data, response) = try await transport.data(for: URLRequest(url: url))
            return Self.listing(data, response)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .cannotConnectToHost: return .notRunning
            case .timedOut: return Self.failed(.timedOut)
            default: return Self.failed(.connectionFailed)
            }
        } catch OllamaModelTransport.Failure.answerTooLarge {
            return Self.failed(.answerTooLarge)
        } catch {
            return Self.failed(.connectionFailed)
        }
    }

    /// `localhost` becomes the loopback address itself, so no name lookup can send the request away.
    private func tagsURL() -> URL? {
        guard let address,
              var components = URLComponents(url: address, resolvingAgainstBaseURL: true),
              components.scheme?.lowercased() == "http",
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              ["", "/"].contains(components.path)
        else { return nil }
        switch components.host?.lowercased() {
        case "127.0.0.1", "localhost": components.host = "127.0.0.1"
        case "::1", "[::1]": break
        default: return nil
        }
        components.path = "/api/tags"
        return components.url
    }

    private static func listing(_ data: Data, _ response: URLResponse) -> OllamaModelListing {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { return failed(.unreadableAnswer) }
        if (300..<400).contains(status) { return failed(.redirected) }
        guard status == 200 else { return failed(.unexpectedStatus(status)) }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return failed(.unreadableAnswer) }
        let models = answer.models.compactMap(\.model)
        return .listed(models, unreadable: answer.models.count - models.count)
    }

    private static func failed(_ failure: OllamaModelListFailure) -> OllamaModelListing {
        WegaLog.warning(.network, "Ollama model list failed: \(failure)")
        return .failed(failure)
    }

    private struct Answer: Decodable {
        let models: [Row]
    }

    /// A damaged field or row costs only itself. The server a cloud model runs on is not kept.
    private struct Row: Decodable {
        let model: OllamaModel?

        private enum Key: String, CodingKey {
            case name, size, digest, details
            case remoteModel = "remote_model"
            case remoteHost = "remote_host"
        }

        private enum DetailKey: String, CodingKey {
            case parentModel = "parent_model"
        }

        init(from decoder: any Decoder) {
            guard let row = try? decoder.container(keyedBy: Key.self),
                  let name = try? row.decode(String.self, forKey: .name), !name.isEmpty
            else {
                model = nil
                return
            }
            let size = (try? row.decode(Int64.self, forKey: .size)).flatMap { $0 >= 0 ? $0 : nil }
            let details = try? row.nestedContainer(keyedBy: DetailKey.self, forKey: .details)
            let parent = (try? details?.decode(String.self, forKey: .parentModel)) ?? ""
            let isRemote = [Key.remoteModel, .remoteHost].contains { key in
                (try? row.decode(String.self, forKey: key))?.isEmpty == false
            }
            let kind: OllamaModel.Kind = if isRemote {
                .cloudReference
            } else if parent.isEmpty {
                .local
            } else {
                .ownVariant(base: parent)
            }
            model = OllamaModel(
                name: name, sizeInBytes: size, digest: try? row.decode(String.self, forKey: .digest), kind: kind
            )
        }
    }
}
