import Foundation

/// The transport to PyPI: no redirect is followed, nothing of the user's is sent, nothing is kept, and
/// the answer is bounded in time and size.
struct UVToolRegistryTransport: HTTPTransport {
    struct AnswerTooLarge: Error {}

    private let session: URLSession
    private let byteLimit: Int

    /// A package with many releases answers with several megabytes.
    init(configuration: URLSessionConfiguration = .ephemeral, byteLimit: Int = 48 * 1_048_576) {
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 90
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        session = URLSession(configuration: configuration)
        self.byteLimit = byteLimit
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(for: request, delegate: RedirectRefusal())
        var data = Data()
        for try await byte in bytes {
            guard data.count < byteLimit else {
                bytes.task.cancel()
                throw AnswerTooLarge()
            }
            data.append(byte)
        }
        return (data, response)
    }

    private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            nil
        }
    }
}
