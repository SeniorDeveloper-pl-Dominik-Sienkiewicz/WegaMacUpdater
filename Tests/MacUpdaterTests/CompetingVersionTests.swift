import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Competing version offers for a single installation")
struct CompetingVersionTests {
    @Test(arguments: [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]])
    func newestComparableReleaseWinsRegardlessOfCompletionOrder(_ order: [Int]) {
        let newest = offer(.sparkle, "4.0")
        let rows = [offer(.chatgpt, "2.0"), offer(.cask(token: "fixture"), "3.0"), newest]
        let selected = UpdatePlanner.dedupedByPriority(order.map { rows[$0] })
        #expect(selected == [newest])
    }

    @Test(arguments: ["2.0", "nightly", "2.0 (123)"])
    func uncertainOrEqualReleaseKeepsVendorPriority(_ version: String) {
        let vendor = offer(.chatgpt, "2.0")
        let sparkle = offer(.sparkle, version)
        #expect(UpdatePlanner.dedupedByPriority([sparkle, vendor]) == [vendor])
        #expect(UpdatePlanner.dedupedByPriority([vendor, sparkle]) == [vendor])
    }

    @Test func aBuildCounterCannotOutrankAVendorMarketingReleaseOrHideBrew() {
        var vendor = offer(.chatgpt, "4.0")
        vendor.completionRequirement = .init(version: "4.0")
        var sparkle = offer(.sparkle, "12345")
        sparkle.completionRequirement = .init(version: "12345", field: .buildVersion, scheme: .numericBuild)
        #expect(UpdatePlanner.dedupedByPriority([sparkle, vendor]) == [vendor])
        #expect(UpdatePlanner.dedupedByPriority([vendor, sparkle]) == [vendor])
        #expect(UpdatePlanner.vendorVersionOrder(sparkle, caskVersion: "5.0") == .unknown)
    }

    @Test func incompatibleShortVersionSchemesKeepSourcePriority() {
        var vendor = offer(.chatgpt, "2.0")
        vendor.completionRequirement = .init(version: "2.0", scheme: .buildNumbered)
        var sparkle = offer(.sparkle, "9.0.1")
        sparkle.completionRequirement = .init(version: "9.0.1", scheme: .numericBuild)
        #expect(UpdatePlanner.dedupedByPriority([sparkle, vendor]) == [vendor])
    }

    @Test func aBuildWithItsExplicitReleaseStillMatchesTheCask() {
        var sparkle = offer(.sparkle, "4.0 (12345)")
        sparkle.completionRequirement = .init(version: "12345", field: .buildVersion, scheme: .numericBuild)
        #expect(UpdatePlanner.vendorVersionOrder(sparkle, caskVersion: "4.0") == .orderedSame)
        #expect(UpdatePlanner.vendorVersionOrder(sparkle, caskVersion: "5.0") == .orderedAscending)
    }

    private func offer(_ source: ManualOutdatedApp.UpdateSource, _ version: String) -> ManualOutdatedApp {
        ManualOutdatedApp(name: "Fixture", path: URL(fileURLWithPath: "/fixture/Example.app"),
                          installedVersion: "1.0", availableVersion: version, source: source)
    }
}
