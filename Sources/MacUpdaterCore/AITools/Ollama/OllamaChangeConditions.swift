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

    public static func live() async -> OllamaChangeConditions {
        let folder = OllamaTransferCost.modelsFolder(
            home: FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment
        )
        let conditions = await LiveConditions.snapshot()
        // Zero is what some volumes report instead of an answer.
        let freeBytes = OllamaTransferCost.availableBytes(modelsFolder: folder).flatMap { $0 > 0 ? $0 : nil }
        return OllamaChangeConditions(
            availableBytes: freeBytes, network: conditions.network, power: conditions.power, configuration: .load()
        )
    }
}
