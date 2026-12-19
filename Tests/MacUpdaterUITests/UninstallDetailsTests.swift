import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Uninstall file scope")
struct UninstallDetailsTests {
    private let shared = LeftoverItem(url: URL(fileURLWithPath: "/Demo/Shared"), source: .appName, coTargets: ["other"])
    private let own = LeftoverItem(url: URL(fileURLWithPath: "/Demo/Cache"), source: .bundleIdentifier)

    @Test func openingDetailsDoesNotOptIntoDataRemoval() {
        let detail = UninstallFileScope(items: [own, shared], selection: [], targets: ["app", "other"])
        #expect(detail.requested == 0)
        #expect(detail.kept == 2)
        #expect(detail.protected == 0)
    }

    @Test func aTickedFileSharedWithADeselectedCopyIsKept() {
        let ticks: Set<String> = [own.id, shared.id, "/Demo/Unrelated"]
        let both = UninstallFileScope(items: [own, shared], selection: ticks, targets: ["app", "other"])
        #expect(both.requested == 2)
        let one = UninstallFileScope(items: [own, shared, own], selection: ticks, targets: ["app"])
        #expect(one.requested == 1)
        #expect(one.kept == 1)
        #expect(one.protected == 1)
        #expect(ticks.contains(shared.id))
    }
}
