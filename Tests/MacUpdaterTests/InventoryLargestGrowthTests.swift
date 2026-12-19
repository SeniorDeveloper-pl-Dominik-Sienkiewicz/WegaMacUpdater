import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Largest measured inventory component growth")
struct InventoryLargestGrowthTests {
    typealias Growth = InventoryFootprintChange.LargestGrowth

    struct Scenario: Sendable {
        let previous: InventoryFootprint
        let current: InventoryFootprint
        let expected: Growth

        init(_ previous: InventoryFootprint, _ current: InventoryFootprint, _ expected: Growth) {
            self.previous = previous
            self.current = current
            self.expected = expected
        }
    }

    @Test(arguments: [
        Scenario(size(10, 20, 30), size(15, 40, 35), Growth.growth(components: [.cache], bytes: 20)),
        Scenario(size(10, 20, 30), size(30, 40, 25), Growth.growth(components: [.bundle, .cache], bytes: 20)),
        Scenario(size(100, 20, 30), size(10, 21, 30), Growth.growth(components: [.cache], bytes: 1)),
        Scenario(size(10, 20, 30), size(9, 20, 29), Growth.noGrowth),
        Scenario(size(10, 20, 30), size(10, 20, 30), Growth.noGrowth),
        Scenario(size(10, nil, 30), size(15, 20, 50), Growth.unavailable),
        Scenario(size(10, 20, 30), size(15, nil, 50), Growth.unavailable),
        Scenario(size(10, 20, 30), size(15, nil, nil, library: false), Growth.unavailable),
        Scenario(size(10, nil, nil, library: false), size(15, nil, nil, library: false), Growth.growth(components: [.bundle], bytes: 5)),
        Scenario(size(10, 20, 30), size(10, 21, 33), Growth.growth(components: [.data], bytes: 3)),
        Scenario(size(10, 20, 30), size(15, 21, 33), Growth.growth(components: [.bundle], bytes: 5)),
        Scenario(size(10, 20, 30), size(15, 25, 35), Growth.growth(components: [.bundle, .cache, .data], bytes: 5)),
        Scenario(size(10, nil, nil, library: false), size(15, 20, 30), Growth.unavailable),
        Scenario(size(-1, 0, 0), size(15, 20, 30), Growth.unavailable),
        Scenario(size(10, 20, 30), size(.max, 20, 30), Growth.unavailable)
    ])
    func identifiesLargestGrowthOnlyForComparableMeasurements(scenario: Scenario) async throws {
        let fixture = try CleanupTempHome()
        let history = InventoryFootprintHistory(fileURL: fixture.url("Measurements/latest.json"))
        let app = ApplicationInfo(path: URL(filePath: "/Applications/A.app"), name: "App", bundleIdentifier: "example.app",
                                  version: nil, installDate: nil, updateDate: nil, isManagedByBrew: false)
        let first = Date(timeIntervalSince1970: 100)
        let initial = try await history.record([app.installation: scenario.previous], apps: [app], readAt: first, measuredAt: first)
        #expect(initial.changes[app.installation] == nil)
        let second = first.addingTimeInterval(1)
        let report = try await history.record([app.installation: scenario.current], apps: [app], readAt: second, measuredAt: second)
        let change = try #require(report.changes[app.installation])
        #expect(change.largestGrowth == scenario.expected)
    }

    private static func size(_ bundle: Int64, _ cache: Int64?, _ data: Int64?, library: Bool = true) -> InventoryFootprint {
        InventoryFootprint(bundleBytes: bundle, cacheBytes: cache, dataBytes: data, includesLibrary: library)
    }
}
