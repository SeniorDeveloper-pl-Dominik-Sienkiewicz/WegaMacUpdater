import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@MainActor
@Suite("Queue review across screens")
struct QueueReviewAcceptanceTests {
    private func ready() -> ScanStore {
        let scan = makeScanStoreRuntimeHarness(runner: ScanStoreRuntimeProcessRunner { _ in
            throw CancellationError()
        }).store
        scan.status = .results
        scan.brewOutdated = .init(formulae: [.init(name: "tool", installedVersions: ["1"], currentVersion: "2")],
                                  casks: ["editor", "browser"].map {
                                      BrewOutdatedItem(name: $0, installedVersions: ["1"], currentVersion: "2")
                                  })
        scan.caskProtection = ["editor": .protected, "browser": .protected]
        scan.caskSizes = ["editor": .known(bytes: 120), "browser": .known(bytes: 80)]
        return scan
    }

    @Test func removingHiddenSelectionRecalculatesDownloadsAndBackups() throws {
        let scan = ready()
        scan.selected = ["c:editor", "c:browser", "f:tool"]
        var table = UpdateTableState()
        table.sort(by: .name)
        table.toggle(.apps)
        let rows = table.ordered(scan.visibleItems(for: .all))
        #expect(table.expandedItems(rows, grouping: .urgency).map(\.key) == ["f:tool"])
        let original = try #require(scan.makeReview(for: .all))
        #expect(original.keys == ["c:browser", "c:editor", "f:tool"])
        let before = UpdateReviewSummaryView(scan: scan, targets: original.targets, replacements: [], filter: .all).summary
        #expect(before.targetCount == 3 && before.plannedBackupCount == 2)
        #expect(before.knownBytes == 200 && before.unknownDownloadCount == 1)

        let reduced = try #require(scan.removing("c:editor", from: original, filter: .all))
        #expect(reduced.keys == ["c:browser", "f:tool"])
        #expect(scan.selected == reduced.keys)
        let after = UpdateReviewSummaryView(scan: scan, targets: reduced.targets, replacements: [], filter: .all).summary
        #expect(after.targetCount == 2 && after.plannedBackupCount == 1)
        #expect(after.knownBytes == 80 && after.unknownDownloadCount == 1)
        #expect(!scan.reserveReview(original, filter: .all))
        #expect(scan.reserveReview(reduced, filter: .all))
    }

    @Test func retryLeavesTwoSuccessesIntactAndRequiresCurrentFailure() throws {
        let scan = ready()
        let items = scan.visibleItems(for: .all)
        let outcomes = items.map {
            ItemUpdateOutcome(key: $0.key, name: $0.name, kind: $0.kind,
                              verdict: $0.key == "f:tool" ? .executionFailed : .succeeded)
        }
        let report = UpdateRunReport.make(planned: items, summary: .init(items: outcomes, diagnostics: [], needsSudoPassword: false),
                                          skippedKeys: [], wasStopped: false, finishedAt: Date(),
                                          stillOutdatedKeys: ["f:tool"], confirmed: true)
        scan.setRunReport(report)
        #expect(report.updatedCount == 2 && report.count(.failed) == 1)
        #expect(scan.retryCandidates(for: .all).map(\.key) == ["f:tool"])
        let retry = try #require(scan.makeRetryReview(["f:tool"], for: .all))
        #expect(retry.keys == ["f:tool"])
        scan.brewOutdated = .init(formulae: [], casks: [])
        #expect(!scan.reserveReview(retry, filter: .all))
        #expect(scan.retryCandidates(for: .all).isEmpty)
        #expect(scan.runReport?.updatedCount == 2)
    }
}
