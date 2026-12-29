import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Ollama transfer cost and free space")
struct OllamaTransferCostTests {
    private let configuration = DownloadGate.Configuration(
        largeDownloadThresholdBytes: 1_000,
        lowBatteryThreshold: 0.25,
        unpackedSizeMultiplier: 2,
        safetyMarginBytes: 50
    )

    private func cost(
        modelBytes: Int64? = 500, layers: [OllamaTransferCost.Layer] = [.init(digest: "a", bytes: 100)]
    ) -> OllamaTransferCost {
        OllamaTransferCost(modelBytes: modelBytes, layers: layers, configuration: configuration)
    }

    private func verdict(
        _ cost: OllamaTransferCost,
        available: Int64? = 10_000,
        network: NetworkCondition = .unrestricted,
        power: PowerCondition = .plugged,
        consents: Bool = false
    ) -> OllamaTransferCost.Verdict {
        cost.verdict(
            availableBytes: available, network: network, power: power, consentsToUnknownTransfer: consents
        )
    }

    @Test func modelSizeTransferAndWorkingSpaceAreThreeValues() {
        let result = cost()

        #expect(result.modelBytes == 500)
        #expect(result.transferBytes == 100)
        #expect(result.workingBytes == 150)
    }

    @Test func sharedLayersCountOnce() {
        let result = cost(layers: [
            .init(digest: "a", bytes: 100), .init(digest: "b", bytes: 30), .init(digest: "a", bytes: 100),
        ])

        #expect(result.transferBytes == 130)
    }

    @Test(arguments: [
        [],
        [OllamaTransferCost.Layer(digest: "a", bytes: nil)],
        [OllamaTransferCost.Layer(digest: "a", bytes: 100), .init(digest: "b", bytes: nil)],
        [OllamaTransferCost.Layer(digest: "a", bytes: -1)],
    ])
    func anUnknownTransferStaysUnknown(layers: [OllamaTransferCost.Layer]) {
        let result = cost(layers: layers)

        #expect(result.modelBytes == 500)
        #expect(result.transferBytes == nil)
        #expect(result.workingBytes == nil)
    }

    @Test func anUnknownModelSizeStaysUnknown() {
        #expect(cost(modelBytes: nil).modelBytes == nil)
    }

    @Test func oneByteLessThanTheWorkingSpaceBlocks() {
        #expect(verdict(cost(), available: 149) == .postponed([.insufficientDisk(required: 150, available: 149)]))
    }

    @Test(arguments: [Int64(150), 151])
    func theWorkingSpaceAndMorePass(available: Int64) {
        #expect(verdict(cost(), available: available) == .allowed)
    }

    @Test func unmeasurableFreeSpaceBlocksAKnownNeed() {
        #expect(verdict(cost(), available: nil) == .postponed([.diskSpaceUnknown]))
    }

    @Test(arguments: [nil, Int64(0)])
    func anUnknownNeedLeavesTheSpaceToTheClient(available: Int64?) {
        #expect(verdict(cost(layers: []), available: available, consents: true) == .allowed)
    }

    @Test func anUnknownTransferNeedsItsOwnConsent() {
        #expect(verdict(cost(layers: [])) == .needsUnknownTransferConsent)
    }

    @Test(arguments: [
        (NetworkCondition(isExpensive: true, isConstrained: false), PostponeReason.meteredNetwork),
        (NetworkCondition(isExpensive: false, isConstrained: true), PostponeReason.lowDataMode),
    ])
    func meteredNetworkAndLowDataModePostponeEvenWithConsent(network: NetworkCondition, reason: PostponeReason) {
        #expect(verdict(cost(layers: []), network: network, consents: true) == .postponed([reason]))
        #expect(verdict(cost(), network: network) == .postponed([reason]))
    }

    @Test func aLowBatteryPostponesAsForOtherDownloads() {
        let power = PowerCondition(onBattery: true, batteryFraction: 0.1, thermalSerious: false)

        #expect(verdict(cost(), power: power) == .postponed([.lowBattery]))
    }

    @Test func aPullWarnsThatItMayReplaceAnOwnModelWithNoWayBack() {
        #expect(cost().warnings == [.mayReplaceOwnModel, .oldLayersNotRecoverable])
    }

    @Test(arguments: [
        ([String: String](), "/Users/sample/.ollama/models"),
        (["OLLAMA_MODELS": ""], "/Users/sample/.ollama/models"),
        (["OLLAMA_MODELS": "/Volumes/Big/models"], "/Volumes/Big/models"),
    ])
    func theModelsFolderFollowsItsOverride(environment: [String: String], path: String) {
        let folder = OllamaTransferCost.modelsFolder(
            home: URL(fileURLWithPath: "/Users/sample"), environment: environment
        )

        #expect(folder?.path == path)
    }

    @Test func aRelativeOverrideNamesNoFolderSoFreeSpaceIsUnknown() {
        let folder = OllamaTransferCost.modelsFolder(
            home: URL(fileURLWithPath: "/Users/sample"), environment: ["OLLAMA_MODELS": "models"]
        )

        #expect(folder == nil)
        #expect(OllamaTransferCost.availableBytes(modelsFolder: folder) { _ in 7 } == nil)
    }

    @Test func freeSpaceIsMeasuredWhereTheModelsFolderReallyIs() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("elsewhere")
        let link = root.appendingPathComponent("models")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        var asked: [String] = []

        let free = OllamaTransferCost.availableBytes(modelsFolder: link) { url in
            asked.append(url.lastPathComponent)
            return 7
        }

        #expect(free == 7)
        #expect(asked == ["elsewhere"])
    }
}
