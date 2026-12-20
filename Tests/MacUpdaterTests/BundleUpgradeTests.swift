import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Bundle size before and after an observed version upgrade")
struct BundleUpgradeTests {
    @Test(arguments: ["2.0", "1.0", "0.9", "unknown", "2.invalid", ""])
    func onlyNewerVersionsOfTheSameBundleAreCompared(version: String) async throws {
        let fixture = try CleanupTempHome()
        let file = fixture.url("sizes.json")
        let time = Date(timeIntervalSince1970: 200)
        var app = ApplicationInfo(path: fixture.url("A.app"), name: "A", bundleIdentifier: "test.a",
                                  version: "1.0", installDate: nil, updateDate: nil, isManagedByBrew: false)
        let key = app.installation
        func size(_ bytes: Int64) -> InventoryFootprint {
            InventoryFootprint(bundleBytes: bytes, cacheBytes: nil, dataBytes: nil, includesLibrary: false)
        }
        let first = try await InventoryFootprintHistory(fileURL: file)
            .record([key: size(90)], apps: [app], readAt: time, measuredAt: time)
        #expect(first.upgrades.isEmpty)
        app.version = version
        let later = time.addingTimeInterval(10)
        let second = try await InventoryFootprintHistory(fileURL: file)
            .record([key: size(40)], apps: [app], readAt: later, measuredAt: later)
        if version == "2.0" {
            let comparison = try #require(second.upgrades[key])
            #expect(comparison.previous == "1.0")
            #expect(comparison.current == "2.0")
            #expect(comparison.before == 90)
            #expect(comparison.after == 40)
            #expect(comparison.delta == -50)
        } else {
            #expect(second.upgrades.isEmpty)
        }
    }

    @Test func aLegacyBaselineOrReplacedBundleDoesNotEstablishAnUpgrade() async throws {
        let fixture = try CleanupTempHome()
        let file = fixture.url("sizes.json")
        let time = Date(timeIntervalSince1970: 200)
        var app = ApplicationInfo(path: fixture.url("A.app"), name: "A", bundleIdentifier: "test.a",
                                  version: nil, installDate: nil, updateDate: nil, isManagedByBrew: false)
        let sizes = [app.installation: InventoryFootprint(bundleBytes: 120, cacheBytes: nil, dataBytes: nil, includesLibrary: false)]
        _ = try await InventoryFootprintHistory(fileURL: file).record(sizes, apps: [app], readAt: time, measuredAt: time)
        app.version = "1.0"
        let second = time.addingTimeInterval(10)
        let history = InventoryFootprintHistory(fileURL: file)
        let result = try await history.record(sizes, apps: [app], readAt: second, measuredAt: second)
        #expect(result.upgrades.isEmpty)
        #expect(result.changes[app.installation]?.bundleBytes == 0)
        app.bundleIdentifier = "test.b"
        app.version = "2.0"
        let third = second.addingTimeInterval(10)
        let replaced = try await history.record(sizes, apps: [app], readAt: third, measuredAt: third)
        #expect(replaced.upgrades.isEmpty)
    }
}
