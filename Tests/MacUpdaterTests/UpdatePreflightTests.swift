import Testing
@testable import MacUpdaterCore

@Suite("Update review resource forecast")
struct UpdatePreflightTests {
    private let configuration = DownloadGate.Configuration(
        largeDownloadThresholdBytes: 100, lowBatteryThreshold: 0.2,
        unpackedSizeMultiplier: 2, safetyMarginBytes: 10
    )

    @Test func showsAllConcurrentProblemsInEnforcementOrder() {
        let report = DownloadGate.Preflight(
            sizes: [.known(bytes: 100)], snapshotBytes: 40, availableBytes: 349,
            network: .init(isExpensive: true, isConstrained: true),
            power: .init(onBattery: true, batteryFraction: 0.19, thermalSerious: true),
            configuration: configuration
        )
        #expect(report.reasons == [.insufficientDisk(required: 350, available: 349), .meteredNetwork,
                                   .lowDataMode, .thermal, .lowBattery])
        #expect(report.decision == .postpone(reason: .insufficientDisk(required: 350, available: 349)))
    }

    @Test func exactDiskAndBatteryThresholdsAllowAnEstimatedDownload() {
        let report = DownloadGate.Preflight(
            sizes: [.unknown, .known(bytes: 10), .failed(reason: "timeout")], snapshotBytes: 40, availableBytes: 680,
            network: .unrestricted, power: .init(onBattery: true, batteryFraction: 0.2, thermalSerious: false),
            configuration: configuration
        )
        #expect(report.estimatedDownloads == 2)
        #expect(report.requiredBytes == 680)
        #expect(report.reasons.isEmpty)
        #expect(report.decision == .allow)
    }

    @Test func unknownDiskCannotHideAnotherVetoAndOverflowCannotWrapToFreeSpace() {
        let report = DownloadGate.Preflight(
            sizes: [.known(bytes: .max), .known(bytes: 5)], snapshotBytes: 40, availableBytes: nil,
            network: .init(isExpensive: false, isConstrained: true), power: .plugged, configuration: configuration
        )
        #expect(report.requiredBytes == .max)
        #expect(report.reasons == [.diskSpaceUnknown, .lowDataMode])
    }
}
