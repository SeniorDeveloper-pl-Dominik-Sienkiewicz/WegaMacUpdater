import Foundation

/// What a download is weighed against at the moment of the read.
public struct OllamaChangeConditions: Sendable {
    let availableBytes: Int64?
    let network: NetworkCondition
    let power: PowerCondition
    let configuration: DownloadGate.Configuration

    public init(
        availableBytes: Int64?, network: NetworkCondition, power: PowerCondition, configuration: DownloadGate.Configuration
    ) {
        self.availableBytes = availableBytes
        self.network = network
        self.power = power
        self.configuration = configuration
    }

    /// `models` are what the server of the change listed. The free space stays unknown unless they
    /// prove one of `folders`, so no other disk is ever counted.
    public static func live(models: [OllamaModel], folders: [URL]) async -> OllamaChangeConditions {
        let conditions = await LiveConditions.snapshot()
        return OllamaChangeConditions(
            availableBytes: OllamaModelsSpace.measured(for: models, among: folders).freeBytes,
            network: conditions.network, power: conditions.power, configuration: .load()
        )
    }
}
