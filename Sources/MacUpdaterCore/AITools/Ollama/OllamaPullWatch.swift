import Foundation

/// Reads the lines of one download: how far it is, how it ended and until when it may stand still.
/// It keeps no text of the server, because an error can hold a signed address.
struct OllamaPullWatch: Sendable {
    enum Step: Equatable {
        /// With the progress, when that changed.
        case goesOn(AIToolsTransferProgress?)
        case ended(AIToolsChangeCommandEnd)
    }

    private enum Phase {
        case downloading, verifying, finishing
    }

    private struct LayerProgress {
        var total: Int64?
        var completed: Int64 = 0
        var isNamed = false
    }

    static let silenceLimit = Duration.seconds(120)
    static let standstillLimit = Duration.seconds(300)
    /// A slow external disk. The server says nothing while it reads the layers back.
    static let verifiedBytesPerSecond = 50_000_000.0

    private var layers: [String: LayerProgress] = [:]
    private var phase = Phase.downloading
    private var lastLine: Duration
    private var lastChange: Duration
    private var reported: AIToolsTransferProgress?

    /// `expected` are the layers of the manifest, empty when that is not known.
    init(expected: [OllamaTransferCost.Layer], startedAt start: Duration) {
        for layer in expected { layers[layer.digest] = LayerProgress(total: Self.known(layer.bytes)) }
        lastLine = start
        lastChange = start
    }

    /// The server repeats a line while its own network is dead, so lines alone do not prove progress.
    var deadline: Duration {
        let allowance = phase == .verifying ? verificationTime : .zero
        return min(
            lastLine + max(Self.silenceLimit, allowance), lastChange + max(Self.standstillLimit, allowance)
        )
    }

    mutating func read(_ data: Data, at now: Duration) -> Step {
        lastLine = now
        guard let line = try? JSONDecoder().decode(Line.self, from: data) else { return .ended(.unexpectedAnswer) }
        if line.isError { return .ended(.failed) }
        if let digest = line.digest {
            return .goesOn(note(line, digest: digest, at: now))
        }
        switch line.status {
        case "success": return .ended(.done)
        case "verifying sha256 digest":
            enter(.verifying, at: now)
            return .goesOn(completeNamedLayers())
        case "writing manifest", "removing unused layers", "removing any unused layers": enter(.finishing, at: now)
        default: break
        }
        return .goesOn(nil)
    }

    /// `completed` is left out while it is zero, and falls when the server fetches a part again.
    private mutating func note(_ line: Line, digest: String, at now: Duration) -> AIToolsTransferProgress? {
        enter(.downloading, at: now)
        let before = layers[digest]
        var layer = before ?? LayerProgress()
        layer.total = Self.known(line.total) ?? layer.total
        layer.completed = min(Self.known(line.completed) ?? 0, layer.total ?? .max)
        layer.isNamed = true
        layers[digest] = layer
        if before?.completed != layer.completed { lastChange = now }
        return changedProgress()
    }

    /// The server verifies only what it holds whole, and often sends no last line for a layer.
    private mutating func completeNamedLayers() -> AIToolsTransferProgress? {
        for (digest, layer) in layers where layer.isNamed {
            layers[digest]?.completed = layer.total ?? layer.completed
        }
        return changedProgress()
    }

    private mutating func changedProgress() -> AIToolsTransferProgress? {
        let progress = AIToolsTransferProgress(completedBytes: completedBytes, totalBytes: totalBytes)
        guard progress != reported else { return nil }
        reported = progress
        return progress
    }

    private mutating func enter(_ next: Phase, at now: Duration) {
        guard phase != next else { return }
        phase = next
        lastChange = now
    }

    private var completedBytes: Int64 {
        layers.values.map(\.completed).reduce(0, OllamaTransferCost.saturatingSum)
    }

    private var totalBytes: Int64? {
        let totals = layers.values.compactMap(\.total)
        return totals.count == layers.count ? totals.reduce(0, OllamaTransferCost.saturatingSum) : nil
    }

    private var verificationTime: Duration {
        .seconds(Double(totalBytes ?? completedBytes) / Self.verifiedBytesPerSecond)
    }

    private static func known(_ bytes: Int64?) -> Int64? {
        bytes.flatMap { $0 >= 0 ? $0 : nil }
    }

    /// A field of an unexpected type counts as missing.
    private struct Line: Decodable {
        let status: String?
        let digest: String?
        let total: Int64?
        let completed: Int64?
        let isError: Bool

        private enum Key: String, CodingKey {
            case status, digest, total, completed, error
        }

        init(from decoder: any Decoder) throws {
            let line = try decoder.container(keyedBy: Key.self)
            status = try? line.decode(String.self, forKey: .status)
            digest = try? line.decode(String.self, forKey: .digest)
            total = try? line.decode(Int64.self, forKey: .total)
            completed = try? line.decode(Int64.self, forKey: .completed)
            isError = line.contains(.error)
        }
    }
}
