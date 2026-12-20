import Foundation
import MacUpdaterCore

/// Live inputs for the pure `DownloadGate`, shared by window and unattended paths.
enum DownloadResourcePreflight {
    static func probe(
        tokens: [String],
        downloads: [String: CaskDownloadInfo]
    ) async -> [String: DownloadSizeProbeResult] {
        let probe = DownloadSizeProbe()
        var results: [String: DownloadSizeProbeResult] = [:]
        for token in tokens {
            guard let url = downloads[token]?.url else {
                results[token] = .unknown
                continue
            }
            results[token] = await probe.probe(urlString: url)
        }
        return results
    }

    struct Measurement: Sendable {
        let snapshotBytes: Int64
        let availableBytes: Int64?
        let network: NetworkCondition
        let power: PowerCondition
        let configuration: DownloadGate.Configuration

        func forecast(tokens: [String], sizes: [String: DownloadSizeProbeResult]) -> DownloadGate.Preflight {
            DownloadGate.Preflight(
                sizes: tokens.map { sizes[$0] ?? .unknown }, snapshotBytes: snapshotBytes, availableBytes: availableBytes,
                network: network, power: power, configuration: configuration
            )
        }
    }

    static func measure(appURLs: [URL]) async -> Measurement {
        let configuration = DownloadGate.Configuration.load()
        let bytes = DiskResourceProbe.snapshotBytes(appURLs: appURLs)
        let conditions = await LiveConditions.snapshot()
        return Measurement(snapshotBytes: bytes, availableBytes: DiskResourceProbe.availableBytes(),
                           network: conditions.network, power: conditions.power, configuration: configuration)
    }

    static func decision(
        tokens: [String],
        downloadSizes: [String: DownloadSizeProbeResult],
        appPaths: [String: URL]
    ) async -> DownloadGate.Decision {
        let measurement = await measure(appURLs: tokens.compactMap { appPaths[$0] })
        return measurement.forecast(tokens: tokens, sizes: downloadSizes).decision
    }
}
