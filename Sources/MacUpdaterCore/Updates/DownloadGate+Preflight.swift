import Foundation

extension DownloadGate {
    package struct Preflight: Sendable {
        package let requiredBytes: Int64
        package let availableBytes: Int64?
        package let snapshotBytes: Int64
        package let estimatedDownloads: Int
        package let reasons: [PostponeReason]

        package var decision: Decision { reasons.first.map(Decision.postpone) ?? .allow }

        package init(
            sizes: [DownloadSizeProbeResult], snapshotBytes: Int64,
            availableBytes: Int64?, network: NetworkCondition, power: PowerCondition, configuration: Configuration
        ) {
            var estimates = 0
            let bytes = sizes.reduce(Int64.zero) { total, size in
                let value: Int64
                if case .known(let known) = size, known >= 0 {
                    value = known
                } else {
                    estimates += 1
                    value = configuration.largeDownloadThresholdBytes
                }
                let (sum, overflow) = total.addingReportingOverflow(value)
                return overflow ? .max : sum
            }
            let resources = Resources(downloadBytes: bytes, snapshotBytes: snapshotBytes)
            estimatedDownloads = estimates
            self.snapshotBytes = resources.snapshotBytes
            requiredBytes = resources.requiredDiskBytes(configuration: configuration)
            self.availableBytes = availableBytes
            reasons = DownloadGate.obstacles(
                required: requiredBytes, available: availableBytes, network: network,
                power: power, configuration: configuration
            )
        }
    }

    static func obstacles(
        required: Int64, available: Int64?, network: NetworkCondition, power: PowerCondition,
        configuration: Configuration
    ) -> [PostponeReason] {
        var reasons: [PostponeReason] = []
        if let available {
            if available < required {
                reasons.append(.insufficientDisk(required: required, available: available))
            }
        } else {
            reasons.append(.diskSpaceUnknown)
        }
        if network.isExpensive { reasons.append(.meteredNetwork) }
        if network.isConstrained { reasons.append(.lowDataMode) }
        if power.thermalSerious { reasons.append(.thermal) }
        if power.onBattery, let fraction = power.batteryFraction, fraction < configuration.lowBatteryThreshold {
            reasons.append(.lowBattery)
        }
        return reasons
    }
}
