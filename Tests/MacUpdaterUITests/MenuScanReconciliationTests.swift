import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Menu and window results stay consistent") @MainActor
struct MenuScanReconciliationTests {
    @Test func aFailedScanStaysIncompleteAfterRestart() async {
        let (defaults, teardown) = TestDefaults.isolated("menu-failed-scan")
        defer { teardown() }
        let date = Date(timeIntervalSinceReferenceDate: 721_000_000)
        let agent = MenuBarAgent(defaults: defaults) { _ in
            MenuBarScanResult(brew: nil, mas: [], npm: [], manualApps: [], failedChecks: 1, scannedAt: date, total: 0)
        }

        await agent.checkNow()
        let reopened = MenuBarAgent(defaults: defaults)
        #expect(reopened.lastCheck == date)
        #expect(reopened.lastCheckFailed)
        #expect(reopened.lastCheckIncomplete)
    }

    @Test func aDelayedAgentReadCannotReplaceANewerWindowResult() async {
        let (defaults, teardown) = TestDefaults.isolated("menu-racing-scans")
        defer { teardown() }
        let date = Date(timeIntervalSinceReferenceDate: 721_000_000)
        let app = MasOutdatedApp(appStoreID: "123", name: "Example", installedVersion: "1", currentVersion: "2")
        let window = MenuBarScanResult(
            brew: nil, mas: [app], npm: [], manualApps: [], failedChecks: 1, scannedAt: date, total: 1,
            sources: ScanSourceReports(mas: ScanSourceReport(outcome: .succeeded))
        )
        weak var menu: MenuBarAgent?
        let agent = MenuBarAgent(defaults: defaults) { _ in
            menu?.setWindowScanRunning(true)
            menu?.reportWindowScan(window, fingerprint: "window")
            menu?.setWindowScanRunning(false)
            return MenuBarScanResult(brew: nil, mas: [], npm: [], manualApps: [], failedChecks: 0,
                                     scannedAt: date.addingTimeInterval(1), total: 0)
        }
        menu = agent
        await agent.checkNow()
        #expect(agent.lastResult == window)
        #expect(agent.latestOrigin == .window)
        #expect(agent.latestReports == window.sources)
        #expect(agent.updateCount == 1)
        #expect(agent.outdatedEntries.map(\.name) == ["Example"])
        #expect(agent.lastCheck == date)
        #expect(agent.lastCheckIncomplete && !agent.lastCheckFailed)
    }

    @Test func olderAndEqualTimestampsDoNotReplaceAnAcceptedResult() async {
        let (defaults, teardown) = TestDefaults.isolated("menu-old-scan")
        defer { teardown() }
        let date = Date(timeIntervalSinceReferenceDate: 721_000_000)
        let current = MenuBarScanResult(brew: nil, mas: [], npm: [], manualApps: [], failedChecks: 0, scannedAt: date, total: 0)
        let agent = MenuBarAgent(defaults: defaults) { _ in current }
        await agent.checkNow()
        for delta in [-1.0, 0.0] {
            var stale = current
            stale.scannedAt = date.addingTimeInterval(delta)
            stale.failedChecks = 1
            agent.reportWindowScan(stale, fingerprint: "")
            #expect(agent.latestOrigin == .agent)
            #expect(agent.lastResult == current)
            #expect(!agent.lastCheckIncomplete)
        }
    }
}
