import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Shared check schedule") @MainActor
struct ScheduleLifecycleTests {
    @Test func reopeningAndReschedulingKeepOneCheckAndOffStopsTheLoop() async {
        let (defaults, teardown) = TestDefaults.isolated("schedule-change")
        defer { teardown() }
        let (events, signal) = AsyncStream<Void>.makeStream()
        var iterator = events.makeAsyncIterator()
        let (pause, release) = AsyncStream<Void>.makeStream()
        var calls = 0
        let agent = MenuBarAgent(defaults: defaults) { _ in
            calls += 1
            signal.yield()
            for await _ in pause { break }
            signal.yield()
            return MenuBarScanResult(brew: nil, mas: [], npm: [], manualApps: [], failedChecks: 0, scannedAt: .now, total: 0)
        }
        agent.interval = .hourly
        #expect(!agent.isPolling)
        agent.start()
        _ = await iterator.next()
        #expect(agent.isPolling && agent.isChecking)
        agent.interval = .daily
        agent.start()
        agent.start()
        #expect(agent.isPolling && agent.isChecking)
        #expect(MenuBarAgent(defaults: defaults).interval == .daily)
        agent.interval = .off
        agent.start()
        #expect(!agent.isPolling)
        release.finish()
        _ = await iterator.next()
        #expect(calls == 1)
        #expect(agent.lastCheck == nil)
        #expect(MenuBarAgent(defaults: defaults).interval == .off)
    }

    @Test func aReopenedScheduleUsesTheSavedCheckWithoutStartingWork() {
        let (defaults, teardown) = TestDefaults.isolated("schedule-reopen")
        defer { teardown() }
        let time = Date(timeIntervalSinceReferenceDate: 700_000_000)
        defaults.set(time.timeIntervalSinceReferenceDate, forKey: "wega.menubar.lastCheck")
        let agent = MenuBarAgent(defaults: defaults)
        for interval in CheckInterval.allCases {
            agent.interval = interval
            let reopened = MenuBarAgent(defaults: defaults)
            #expect(reopened.lastCheck == time)
            #expect(reopened.interval == interval)
            #expect(!reopened.isPolling)
            #expect(reopened.nextScheduledCheck(now: time) == interval.seconds.map { time.addingTimeInterval($0) })
        }
        agent.setWindowScanRunning(true)
        #expect(agent.nextScheduledCheck(now: time) == nil)
    }
}
