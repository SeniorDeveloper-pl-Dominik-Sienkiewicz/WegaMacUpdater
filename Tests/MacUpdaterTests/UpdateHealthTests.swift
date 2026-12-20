import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Inventory health and batch isolation")
struct UpdateHealthTests {
    @Test func separatesNeverConfirmedFromThirtyDaysAndInvalidClock() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(CheckAge(lastSuccess: nil, now: now) == .unknown)
        #expect(CheckAge(lastSuccess: now.addingTimeInterval(1), now: now) == .unknown)
        #expect(CheckAge(lastSuccess: now.addingTimeInterval(-2_592_000), now: now) == .overdue)
        #expect(CheckAge(lastSuccess: now.addingTimeInterval(-2_591_999), now: now) == .recent)
    }

    @Test func urgentChecksCanOverlapPendingUpdatesWithoutDoubleCountingInstallations() {
        let report = InventoryHealth(rows: [(.failed, .overdue), (.current, .recent), (.updateAvailable, .unknown),
                                            (.excluded, .recent), (.noSource, .unknown), (.stale, .overdue)])
        #expect(report.total == 6)
        #expect(report.overdue == 2)
        #expect(report.unknown == 2)
        #expect(report.attention == 3)
        #expect(report.available == 1)
        #expect(report.current == 1)
        #expect(report.excluded == 1)
    }

    @Test func aSevereCaskVerdictHoldsOnlySubsequentCasksUntilTheNextRun() {
        for failure in [CaskValidationVerdict.rolledBack, .rollbackFailed,
                        .publisherChanged(old: "A", new: "B"), .publisherChangedAndRolledBack(old: "A", new: "B")] {
            var gate = CaskBatchGate()
            for other in [CaskValidationVerdict.healthy, .notUpgraded, .replacedByAppUpdater(version: "2")] {
                gate.observe(other)
            }
            gate.observe(nil)
            #expect(!gate.isClosed)
            gate.observe(failure)
            gate.observe(.healthy)
            #expect(gate.isClosed)
            #expect(!CaskBatchGate().isClosed)
        }
    }

    @Test func singleMeasurementFromOlderReleaseSurvivesIncompleteReadAndIsDroppedAfterRemoval() async throws {
        let folder = try CleanupTempHome()
        let url = folder.url("old.json")
        let app = ApplicationInfo(path: folder.url("Example.app"), name: "Example", bundleIdentifier: "org.test.app",
                                  version: "1", installDate: nil, updateDate: nil, isManagedByBrew: false)
        let old: [String: Any] = ["measuredAt": 1, "entries": [app.installation.rawValue: [
            "bundleID": "org.test.app", "size": ["bundleBytes": 11, "includesLibrary": false] as [String: Any]
        ] as [String: Any]]]
        try JSONSerialization.data(withJSONObject: old).write(to: url)
        func measure(_ instant: TimeInterval, bytes: Int64?) async throws -> [Int64]? {
            let time = Date(timeIntervalSinceReferenceDate: instant)
            let size = InventoryFootprint(bundleBytes: bytes, cacheBytes: nil, dataBytes: nil, includesLibrary: false)
            let report = try await InventoryFootprintHistory(fileURL: url).record(
                [app.installation: size], apps: [app], readAt: time, measuredAt: time)
            return report.history[app.installation]?.map(\.bytes)
        }
        #expect(try await measure(2, bytes: nil) == [11])
        #expect(try await measure(3, bytes: 33) == [11, 33])
        let removedAt = Date(timeIntervalSinceReferenceDate: 4)
        _ = try await InventoryFootprintHistory(fileURL: url).record([:], apps: [], readAt: removedAt, measuredAt: removedAt)
        #expect(try await measure(5, bytes: 55) == [55])
    }

    @Test func trendsPersistOnlyComparableCompleteSamplesAndForgetReplacedApps() async throws {
        let folder = try CleanupTempHome()
        let url = folder.url("history.json")
        let app = ApplicationInfo(path: folder.url("Example.app"), name: "Example", bundleIdentifier: "org.test.app",
                                  version: "1", installDate: nil, updateDate: nil, isManagedByBrew: false)
        func record(_ day: Int, app: ApplicationInfo, library: Bool = false) async throws -> [Int64] {
            let time = Date(timeIntervalSince1970: Double(day * 86_400))
            let size = InventoryFootprint(bundleBytes: Int64(day), cacheBytes: 2, dataBytes: 3, includesLibrary: library)
            let report = try await InventoryFootprintHistory(fileURL: url).record(
                [app.installation: size], apps: [app], readAt: time, measuredAt: time)
            return report.history[app.installation]?.map(\.bytes) ?? []
        }
        for day in 1...12 { _ = try await record(day, app: app) }
        #expect(try await record(13, app: app) == Array(Int64(2)...13))
        #expect(try await record(14, app: app, library: true) == [19])
        var other = app
        other.bundleIdentifier = "org.test.replacement"
        #expect(try await record(15, app: other, library: true) == [20])
    }
}
