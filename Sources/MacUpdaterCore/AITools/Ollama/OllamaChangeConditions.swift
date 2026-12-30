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
        let conditions = await LiveConditions.snapshot()
        return OllamaChangeConditions(
            availableBytes: await availableBytes(settings: .live()),
            network: conditions.network, power: conditions.power, configuration: .load()
        )
    }

    /// `nil` unless the folder of the models is proven, so no other disk is ever counted.
    static func availableBytes(
        settings: OllamaSettings, transport: any HTTPTransport = OllamaModelTransport(),
        probe: (URL) -> Int64? = { DiskResourceProbe.availableBytes(at: $0) }
    ) async -> Int64? {
        let lister = OllamaModelLister(address: settings.address, transport: transport)
        guard case .listed(let models, _)? = try? await lister.list() else { return nil }
        return OllamaModelsSpace.measured(for: models, among: settings.modelsFolders, probe: probe).freeBytes
    }
}
