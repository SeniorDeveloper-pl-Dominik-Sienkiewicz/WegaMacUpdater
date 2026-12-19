import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@MainActor
@Suite("Pending update deep links")
struct UpdateRevealTests {
    private let key = "m:/Demo/Two/Example.app"

    @Test func aSingleUpdateKeepsItsInstallationPrivateAndAggregatesNeverGuess() {
        let payload = NotificationRouting.payload(forPendingKeys: [key])
        #expect(NotificationRouting.destination(from: payload) == .updates(.all))
        #expect(!payload.values.contains { $0.contains("/Demo") })
        #expect(NotificationRouting.target(from: payload) == NotificationRouting.Target(key: key))
        for keys in [[], [key, "f:tool"]] {
            #expect(NotificationRouting.target(from: NotificationRouting.payload(forPendingKeys: keys)) == nil)
        }
        var invalid = payload
        invalid[NotificationRouting.destinationKey] = SidebarSelection.logs.rawValue
        #expect(NotificationRouting.target(from: invalid) == nil)
    }

    @Test func aClosedWindowWaitsForItsResultAndNeverInspectsAnotherCopy() {
        let (defaults, teardown) = TestDefaults.isolated("update-reveal")
        defer { teardown() }
        let router = NotificationRouter(defaults: defaults)
        router.activateApp = {}
        router.findMainWindow = { nil }
        let scan = ScanStore()
        let target = NotificationRouting.Target(key: key)
        router.route(to: .updates(.all), target: target)
        router.revealIfReady(in: scan)
        scan.status = .results
        scan.manualOutdated = ["One", "Two"].map {
            ManualOutdatedApp(name: "Example", path: URL(fileURLWithPath: "/Demo/\($0)/Example.app"),
                              installedVersion: "1", availableVersion: "2", source: .obsidian)
        }
        router.revealIfReady(in: scan)
        #expect(scan.inspectedKey == key)
        #expect(scan.inspectedUpdate == .manual(scan.manualOutdated[1]))
        scan.inspectedKey = nil
        router.revealIfReady(in: scan)
        #expect(scan.inspectedKey == nil)

        scan.manualOutdated.removeLast()
        scan.inspectedKey = "m:/Demo/One/Example.app"
        router.route(to: .updates(.all), target: target)
        router.revealIfReady(in: scan)
        #expect(scan.inspectedKey == nil)
        #expect(scan.inspectedUpdate == nil)
    }
}
