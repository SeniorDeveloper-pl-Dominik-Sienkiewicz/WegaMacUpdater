import Foundation

/// Sends one request to the local server and hands over its answer line by line.
public protocol OllamaPullTransport: Sendable {
    /// Returns the HTTP status once the stream ended or `onLine` gave `false`, which closes the
    /// connection, as cancelling does. The body of any answer but 200 is not read.
    func stream(_ request: URLRequest, onLine: (Data) -> Bool) async throws -> Int
}

/// Follows no redirect, uses no proxy and bounds a line, not the time: how long a download may stand
/// still is decided by ``OllamaPullWatch``.
public struct OllamaPullConnection: OllamaPullTransport {
    public enum Failure: Error, Equatable {
        case lineTooLong
    }

    /// Longer than any download. A session's own limits are 60 seconds of silence and 7 days in all.
    static let timeLimit: TimeInterval = 365 * 24 * 3_600

    private let configuration: URLSessionConfiguration
    private let lineLimit: Int

    public init(configuration: URLSessionConfiguration = .ephemeral, lineLimit: Int = 65_536) {
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForRequest = Self.timeLimit
        configuration.timeoutIntervalForResource = Self.timeLimit
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        self.configuration = configuration
        self.lineLimit = lineLimit
    }

    public func stream(_ request: URLRequest, onLine: (Data) -> Bool) async throws -> Int {
        // A session of its own never reuses a connection, so nothing is sent again behind our back.
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = request
        request.timeoutInterval = Self.timeLimit
        return try await withTaskCancellationHandler {
            let (bytes, response) = try await session.bytes(for: request, delegate: RedirectRefusal())
            guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
            if status == 200 { try await read(bytes, onLine: onLine) }
            return status
        } onCancel: {
            session.invalidateAndCancel()
        }
    }

    /// A rest without a line end is a cut line, so it is dropped.
    private func read(_ bytes: URLSession.AsyncBytes, onLine: (Data) -> Bool) async throws {
        var line = Data()
        for try await byte in bytes {
            if byte == UInt8(ascii: "\n") {
                if !line.isEmpty, !onLine(line) { return }
                line.removeAll(keepingCapacity: true)
            } else {
                guard line.count < lineLimit else { throw Failure.lineTooLong }
                line.append(byte)
            }
        }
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
