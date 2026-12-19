import Foundation
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@MainActor
struct GuideSessionTests {
    @Test func finishingWithoutAScanDoesNotInventACheckOrMakeTheScheduleImmediatelyDue() throws {
        let (defaults, teardown) = TestDefaults.isolated("guide-schedule")
        defer { teardown() }
        let agent = MenuBarAgent(defaults: defaults) { _ in
            Issue.record("The tutorial must not start a check")
            return .init(brew: nil, mas: [], npm: [], manualApps: [], failedChecks: 0, scannedAt: .now, total: 0)
        }
        agent.interval = .hourly
        let now = Date()
        agent.start(afterGuide: true)
        defer { agent.interval = .off }
        let next = try #require(agent.nextScheduledCheck(now: now))
        #expect(next.timeIntervalSince(now) >= 3599)
        #expect(agent.lastCheck == nil)
    }

    @Test func theLastPageUsesOnlyLiveWindowProgressAndRespectsTheScanGate() {
        let scan = ScanStore(startupRecoveryPending: true)
        #expect(!GuideScanState(scan: scan, agentBusy: false).canScan)
        scan.progress = .running(.manual)
        let background = GuideScanState(scan: scan, agentBusy: true)
        #expect(background.busy)
        #expect(background.progress.fraction == nil)
        scan.status = .checking
        let live = GuideScanState(scan: scan, agentBusy: false)
        #expect(live.busy)
        #expect(live.progress.fraction != nil)
        #expect(!live.canScan)
        scan.progress = .finished
        #expect(GuideScanState(scan: scan, agentBusy: false).progress.fraction == nil)
    }

    @Test func firstRunWaitsForForegroundRecoveryAndAlerts() {
        let (defaults, teardown) = TestDefaults.isolated("first-guide")
        defer { teardown() }
        let guide = GuideSession(defaults: defaults, hasSnapshot: false, background: false)
        #expect(guide.defersLaunchScan)
        #expect(!guide.shouldPresent(active: false, blocked: false))
        #expect(!guide.shouldPresent(active: true, blocked: true))
        #expect(guide.shouldPresent(active: true, blocked: false))
        guide.close(.skipped)
        #expect(!guide.shouldPresent(active: true, blocked: false))
        let next = GuideSession(defaults: defaults, hasSnapshot: false, background: false)
        #expect(!next.defersLaunchScan)
        #expect(!next.shouldPresent(active: true, blocked: false))
        next.request()
        #expect(next.shouldPresent(active: true, blocked: false))
        next.close(.finished)
        #expect(!next.shouldPresent(active: true, blocked: false))
    }

    @Test func backgroundAndExistingInstallationsOnlyShowTheGuideOnRequest() {
        for evidence in ["background", "snapshot", "wega.activeTab", "wega.sidebarSelection", "wega.menubar.lastCheck"] {
            let (defaults, teardown) = TestDefaults.isolated("prior-guide")
            defer { teardown() }
            if evidence.hasPrefix("wega.") { defaults.set(1, forKey: evidence) }
            let guide = GuideSession(defaults: defaults, hasSnapshot: evidence == "snapshot", background: evidence == "background")
            #expect(!guide.defersLaunchScan)
            #expect(!guide.shouldPresent(active: true, blocked: false))
            guide.request()
            #expect(!guide.shouldPresent(active: true, blocked: true))
            #expect(guide.shouldPresent(active: true, blocked: false))
        }
    }

    @Test func replayCannotOverrideBusyStateOrStartASecondScan() {
        let (defaults, teardown) = TestDefaults.isolated("guide-replay")
        defer { teardown() }
        let guide = GuideSession(defaults: defaults, hasSnapshot: true, background: false)
        guide.request()
        #expect(!guide.acceptScan(canScan: false))
        #expect(guide.acceptScan(canScan: true))
        #expect(!guide.acceptScan(canScan: true))
        #expect(!guide.shouldPresent(active: true, blocked: false))
    }

    @Test func aNewGuideRevisionDoesNotInterruptReturningUsers() {
        let (defaults, teardown) = TestDefaults.isolated("revised-guide")
        defer { teardown() }
        GuideSession(defaults: defaults, hasSnapshot: false, background: false, version: 1).close(.skipped)
        let updated = GuideSession(defaults: defaults, hasSnapshot: false, background: false, version: 2)
        #expect(!updated.shouldPresent(active: true, blocked: false))
        #expect(updated.offersReplay)
        updated.request()
        updated.close(.finished)
        #expect(!updated.offersReplay)
    }
}
