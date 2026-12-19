import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Reviewed update execution") @MainActor
struct UpdateReviewTests {
    @Test func aDifferentVendorHandoffWithTheSameCountRequiresAnotherReview() throws {
        let scan = ready()
        func vendor(_ name: String) -> ManualOutdatedApp {
            ManualOutdatedApp(name: name, path: URL(fileURLWithPath: "/Demo/\(name).app"),
                              installedVersion: "1", availableVersion: "2", source: .obsidian)
        }
        scan.manualOutdated = [vendor("A")]
        let plan = try #require(scan.makeReview(for: .all))
        scan.manualOutdated = [vendor("B")]
        #expect(scan.handOffCount(for: .all) == 1)
        #expect(!scan.matchesReview(plan, filter: .all))
    }

    @Test func cancelledSizeChecksCannotPopulateANewReviewsCache() async {
        let scan = ready()
        scan.caskDownloads["browser"] = .init(token: "browser", url: "file:///Demo/Unavailable", sha256: nil)
        let task = Task { @MainActor in
            await scan.probeDownloadSizes(targetKeys: ["c:browser"])
        }
        task.cancel()
        await task.value
        #expect(scan.caskSizes.isEmpty && !scan.probingSizes)
    }

    @Test func changedBackupCoverageRequiresANewDecision() throws {
        let scan = ready()
        scan.caskProtection["browser"] = .protected
        let plan = try #require(scan.makeReview(for: .all))
        scan.caskProtection.removeValue(forKey: "browser")
        scan.caskProtectionResolved.insert("browser")
        #expect(!scan.reserveReview(plan, filter: .all))
    }

    @Test func takeoverCannotSurviveLossOfItsInstallationEvidence() throws {
        let scan = ready()
        let app = ManualOutdatedApp(name: "Example", path: URL(fileURLWithPath: "/Applications/Example.app"),
                                    installedVersion: "1", availableVersion: "2", source: .cask(token: "example"),
                                    bundleIdentifier: "org.example.demo")
        scan.manualOutdated = [app]
        scan.caskProfiles["example"] = .init(token: "example", homepage: nil,
                                             artifacts: [.init(kind: .app, names: ["Example.app"])])
        scan.selected.insert(QueuedCaskReplacement.key(for: app))
        let plan = try #require(scan.makeReview(for: .all))
        #expect(plan.replacements.count == 1 && plan.packageItems.count == 2)
        scan.caskProfiles["example"] = nil
        #expect(!scan.reserveReview(plan, filter: .all))
    }

    private func ready() -> ScanStore {
        let scan = ScanStore()
        scan.status = .results
        scan.brewOutdated = BrewOutdated(formulae: [
            BrewOutdatedItem(name: "tool", installedVersions: ["1"], currentVersion: "2")
        ], casks: [BrewOutdatedItem(name: "browser", installedVersions: ["1"], currentVersion: "3")])
        scan.selected = ["f:tool", "c:browser"]
        return scan
    }

    @Test func changedEvidenceAndBusySourcesInvalidateTheWholePlan() throws {
        let scan = ready()
        let plan = try #require(scan.makeReview(for: .all))
        #expect(scan.matchesReview(plan, filter: .all))
        #expect(!scan.matchesReview(plan, filter: .apps))
        scan.updating = true
        #expect(!scan.matchesReview(plan, filter: .all))
        scan.updating = false
        scan.caskIconPaths["browser"] = URL(fileURLWithPath: "/Demo/Other.app")
        #expect(!scan.matchesReview(plan, filter: .all))
        scan.caskIconPaths = [:]
        scan.caskDownloads["browser"] = .init(token: "browser", url: "https://example.org/new", sha256: nil)
        #expect(!scan.matchesReview(plan, filter: .all))
        scan.caskDownloads = [:]
        scan.brewOutdated = .init(formulae: [
            BrewOutdatedItem(name: "tool", installedVersions: ["1"], currentVersion: "4")
        ], casks: [BrewOutdatedItem(name: "browser", installedVersions: ["1"], currentVersion: "3")])
        #expect(!scan.matchesReview(plan, filter: .all))
        #expect(plan.targets.first { $0.key == "f:tool" }?.to == "2")
        #expect(scan.reserveReview(plan, filter: .all) == false)
    }

    @Test func oneApprovalCanOnlyBeConsumedOnce() throws {
        let scan = ready()
        let plan = try #require(scan.makeReview(for: .all))
        #expect(scan.reserveReview(plan, filter: .all))
        #expect(!scan.reserveReview(plan, filter: .all))
        #expect(scan.makeReview(for: .all) == nil)
        scan.selected.remove("f:tool")
        #expect(!scan.canExecuteReview(plan))
    }

    @Test func dismissingTheReviewRevokesItsApprovalWithoutChangingSelection() throws {
        let scan = ready()
        let plan = try #require(scan.makeReview(for: .all))
        scan.showPlanPreview = true
        scan.showPlanPreview = false
        #expect(!scan.reserveReview(plan, filter: .all))
        #expect(scan.selected == plan.keys && !scan.updating)
    }

    @Test func removingTheLastItemBlocksExecution() throws {
        let scan = ready()
        let plan = try #require(scan.makeReview(for: .all))
        let reduced = try #require(scan.removing("f:tool", from: plan, filter: .all))
        #expect(reduced.targets.map(\.key) == ["c:browser"])
        #expect(!scan.matchesReview(plan, filter: .all))
        let empty = try #require(scan.removing("c:browser", from: reduced, filter: .all))
        #expect(empty.targets.isEmpty && scan.selected.isEmpty)
        #expect(!scan.reserveReview(empty, filter: .all))
        #expect(!scan.updating)
    }

    @Test func queueIsExplicitAndSelectionDoesNotStealInspection() {
        let scan = ready()
        #expect(scan.inspectorMode(queue: false) == .overview)
        scan.inspectedKey = "f:tool"
        #expect(scan.inspectorMode(queue: false) == .application)
        #expect(scan.inspectorMode(queue: true) == .queue)
        #expect(scan.inspectedKey == "f:tool" && scan.selected.count == 2)
        scan.updating = true
        #expect(scan.inspectorMode(queue: false) == .working)
    }
}
