import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@MainActor
struct LibraryRoundTripTests {
    @Test func reopeningFromTheMenuRespectsRulesWithoutHidingHistoryOrBackups() throws {
        let (defaults, teardown) = TestDefaults.isolated("library-round-trip")
        defer { teardown() }
        let policies = UpdatePolicyStore(defaults: defaults)
        let scan = ScanStore(policyStore: policies)
        let router = NotificationRouter(defaults: defaults)
        var opens = 0
        router.activateApp = {}
        router.findMainWindow = { nil }
        router.openMainWindow = { opens += 1 }
        let now = Date()
        let result = MenuBarScanResult(
            brew: .init(formulae: [], casks: [.init(name: "demo", installedVersions: ["2"], currentVersion: "3")]),
            mas: [], npm: [], manualApps: [], failedChecks: 0, scannedAt: now, total: 1
        )
        let key = try #require(result.outdatedEntries().first?.key)
        router.route(to: .updates(.all), target: .init(key: key))
        #expect(scan.adoptBackgroundResultIfNewer(result))
        router.revealIfReady(in: scan)
        let item = try #require(scan.allItems.first)
        #expect(scan.inspectedKey == item.key)
        scan.ignoreItem(item)
        #expect(scan.allItems.isEmpty)
        router.route(to: .updates(.all), target: .init(key: key))
        router.revealIfReady(in: scan)
        #expect(opens == 2)
        #expect(scan.inspectedKey == nil)
        #expect(scan.rulesHidingResults.count == 1)

        let operation = UUID()
        let record = UpdateJournalItem(name: "demo", kind: "cask", phase: .succeeded, upgraded: true, rolledBack: false,
                                       publisherChanged: false, previousVersion: "1", installedVersion: "2", operationID: operation)
        let run = UpdateJournalEntry(finishedAt: now, trigger: .manual, items: [record])
        let event = try #require(UpdateHistoryTimeline.days(runs: [run], operations: [], calendar: .current).first?.events.first)
        let copy = UndoableUpdate(operationID: operation, token: "demo", appPath: "/Demo.app", restoredVersion: "1",
                                  updatedAt: now, expiresAt: now.addingTimeInterval(60))
        #expect(event.action(for: record, copies: [copy], now: now) == .undo(copy))
        #expect(event.action(for: record, copies: [], now: now) == .unavailable)
    }
}
