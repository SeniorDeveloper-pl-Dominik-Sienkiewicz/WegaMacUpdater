import Foundation

public struct OllamaTransferCost: Equatable, Sendable {
    public struct Layer: Equatable, Sendable {
        public let digest: String
        public let bytes: Int64?

        public init(digest: String, bytes: Int64?) {
            self.digest = digest
            self.bytes = bytes
        }
    }

    public enum Warning: CaseIterable, Sendable {
        case mayReplaceOwnModel
        case oldLayersNotRecoverable
    }

    public enum Verdict: Equatable, Sendable {
        case postponed([PostponeReason])
        case needsUnknownTransferConsent
        case allowed
    }

    /// What the model weighs now, not what a new pull will fetch.
    public let modelBytes: Int64?
    public let transferBytes: Int64?
    /// Old layers stay until the new ones are stored, and nothing is unpacked, so the pull needs
    /// its transfer plus the safety margin.
    public let workingBytes: Int64?
    private let configuration: DownloadGate.Configuration

    public init(modelBytes: Int64?, layers: [Layer], configuration: DownloadGate.Configuration) {
        self.modelBytes = modelBytes.flatMap(Self.known)
        transferBytes = Self.transferBytes(of: layers)
        workingBytes = transferBytes.map { Self.saturatingSum($0, configuration.safetyMarginBytes) }
        self.configuration = configuration
    }

    /// Origin cannot be established from the model list, so every pull of a listed model carries both.
    public var warnings: [Warning] { Warning.allCases }

    public func verdict(
        availableBytes: Int64?, network: NetworkCondition, power: PowerCondition, consentsToUnknownTransfer: Bool
    ) -> Verdict {
        // With no known need there is nothing to hold free space against: the client finds out.
        let reasons = DownloadGate.obstacles(
            required: workingBytes ?? 0, available: workingBytes == nil ? .max : availableBytes,
            network: network, power: power, configuration: configuration
        )
        if !reasons.isEmpty { return .postponed(reasons) }
        if transferBytes == nil && !consentsToUnknownTransfer { return .needsUnknownTransferConsent }
        return .allowed
    }

    /// `nil` for a relative override: it is relative to the server's directory, which is not known here.
    public static func modelsFolder(home: URL, environment: [String: String]) -> URL? {
        guard let override = environment["OLLAMA_MODELS"], !override.isEmpty else {
            return home.appendingPathComponent(".ollama/models", isDirectory: true)
        }
        return override.hasPrefix("/") ? URL(fileURLWithPath: override, isDirectory: true) : nil
    }

    public static func availableBytes(
        modelsFolder: URL?, probe: (URL) -> Int64? = { DiskResourceProbe.availableBytes(at: $0) }
    ) -> Int64? {
        modelsFolder.flatMap { probe($0.resolvingSymlinksInPath()) }
    }

    private static func transferBytes(of layers: [Layer]) -> Int64? {
        guard !layers.isEmpty else { return nil }
        var sizes: [String: Int64] = [:]
        for layer in layers {
            guard let bytes = layer.bytes.flatMap(known) else { return nil }
            sizes[layer.digest] = max(bytes, sizes[layer.digest] ?? 0)
        }
        return sizes.values.reduce(0, saturatingSum)
    }

    private static func known(_ bytes: Int64) -> Int64? {
        bytes >= 0 ? bytes : nil
    }

    private static func saturatingSum(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? .max : sum
    }
}
