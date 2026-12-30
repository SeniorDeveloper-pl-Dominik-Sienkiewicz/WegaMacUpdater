import Foundation
import Synchronization

/// The time a download is held against.
public struct OllamaPullClock: Sendable {
    /// Counted from any fixed moment.
    let now: @Sendable () -> Duration
    let sleep: @Sendable (Duration) async throws -> Void

    public init(now: @escaping @Sendable () -> Duration, sleep: @escaping @Sendable (Duration) async throws -> Void) {
        self.now = now
        self.sleep = sleep
    }

    /// Stands still while the Mac sleeps: the connection to a server on the same Mac outlives that.
    public static func awake() -> OllamaPullClock {
        let clock = SuspendingClock()
        let start = clock.now
        return OllamaPullClock(now: { clock.now - start }, sleep: { try await clock.sleep(for: $0) })
    }
}

/// Asks the local server once to download a tag, and follows the answer to its end. Files of a
/// download that was not finished stay: the server goes on from them, for another client too.
public struct OllamaPull: Sendable {
    private static let watchInterval = Duration.seconds(5)

    private let transport: any OllamaPullTransport
    private let clock: OllamaPullClock
    private let address: @Sendable () async -> URL?

    public init(
        transport: any OllamaPullTransport = OllamaPullConnection(), clock: OllamaPullClock = .awake(),
        address: @escaping @Sendable () async -> URL? = { OllamaModelLister.defaultAddress }
    ) {
        self.transport = transport
        self.clock = clock
        self.address = address
    }

    func run(
        model: String, expected: [OllamaTransferCost.Layer],
        progress: @escaping @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd {
        guard let request = Self.request(model: model, at: await address()) else { return .couldNotStart }
        guard !Task.isCancelled else { return .stopped }
        let watch = SharedWatch(OllamaPullWatch(expected: expected, startedAt: clock.now()))
        return await withTaskGroup(of: AIToolsChangeCommandEnd?.self) { group in
            group.addTask { await follow(request, watch, progress: progress) }
            group.addTask { await waitForStandstill(watch) }
            defer { group.cancelAll() }
            for await case let end? in group { return end }
            return .stopped
        }
    }

    /// Only a loopback address passes, so no setting can send the request to another computer.
    private static func request(model: String, at address: URL?) -> URLRequest? {
        guard let url = OllamaModelLister.url("/api/pull", at: address),
              let body = try? JSONEncoder().encode(Body(model: model, stream: true)) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return request
    }

    private func follow(
        _ request: URLRequest, _ watch: SharedWatch, progress: @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd {
        var end: AIToolsChangeCommandEnd?
        do {
            let status = try await transport.stream(request) { line in
                switch watch.state.withLock({ $0.read(line, at: clock.now()) }) {
                case .goesOn(let change): change.map(progress)
                case .ended(let how): end = how
                }
                return end == nil
            }
            switch status {
            case 200: return end ?? (Task.isCancelled ? .stopped : .connectionLost)
            case 300..<400: return .unexpectedAnswer
            default: return .failed
            }
        } catch OllamaPullConnection.Failure.lineTooLong {
            return .unexpectedAnswer
        } catch {
            if Task.isCancelled { return .stopped }
            // Refused before anything was sent, so the server got no request.
            return (error as? URLError)?.code == .cannotConnectToHost ? .couldNotStart : .connectionLost
        }
    }

    /// `nil` when the download ended first.
    private func waitForStandstill(_ watch: SharedWatch) async -> AIToolsChangeCommandEnd? {
        while !Task.isCancelled {
            let rest = watch.state.withLock(\.deadline) - clock.now()
            guard rest > .zero else { return .tooLong }
            do {
                // The limit gets shorter once the layers are verified, so it is looked at again.
                try await clock.sleep(min(rest, Self.watchInterval))
            } catch {
                return nil
            }
        }
        return nil
    }

    private struct Body: Encodable {
        let model: String
        let stream: Bool
    }

    private final class SharedWatch: Sendable {
        let state: Mutex<OllamaPullWatch>

        init(_ watch: OllamaPullWatch) {
            state = Mutex(watch)
        }
    }
}
