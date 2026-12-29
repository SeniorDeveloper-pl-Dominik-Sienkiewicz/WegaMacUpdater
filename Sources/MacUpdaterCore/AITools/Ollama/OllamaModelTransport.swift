import Foundation

/// The transport for the local server: no redirect is followed, no proxy is used and the
/// answer is bounded in time and size.
public struct OllamaModelTransport: HTTPTransport {
    public enum Failure: Error, Equatable {
        case answerTooLarge
    }

    private let session: URLSession
    private let byteLimit: Int

    public init(configuration: URLSessionConfiguration = .ephemeral, byteLimit: Int = 4 * 1_048_576) {
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 10
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        self.session = URLSession(configuration: configuration)
        self.byteLimit = byteLimit
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(for: request, delegate: RedirectRefusal())
        var data = Data()
        for try await byte in bytes {
            guard data.count < byteLimit else {
                bytes.task.cancel()
                throw Failure.answerTooLarge
            }
            data.append(byte)
        }
        return (data, response)
    }

    private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            nil
        }
    }
}
