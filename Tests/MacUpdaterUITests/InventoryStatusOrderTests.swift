import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Inventory status order")
struct InventoryStatusOrderTests {
    private static let expected: [InstallationCheckStatus] =
        [.updateAvailable, .failed, .stale, .notChecked, .noSource, .excluded, .current]

    private func app(_ name: String) -> ApplicationInfo {
        ApplicationInfo(path: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleIdentifier: nil,
                        version: "1", installDate: nil, updateDate: nil, isManagedByBrew: false)
    }

    @Test("Ascending puts the statuses in the order the screen reads them")
    func ascendingOrder() {
        let apps = Self.expected.reversed().map { app($0.rawValue) }
        let statuses = Dictionary(uniqueKeysWithValues: apps.map { ($0.installation, InstallationCheckStatus(rawValue: $0.name)!) })
        let sorted = apps.sorted(by: InventoryStatusOrder.comparator(ascending: true, statuses: statuses))
        #expect(sorted.map(\.name) == Self.expected.map(\.rawValue))
    }

    @Test("Descending reverses the operands and keeps equal statuses in name order")
    func descendingOrder() {
        let names = ["Beta", "Alpha", "Gamma"]
        let apps = names.map(app)
        let statuses = Dictionary(uniqueKeysWithValues: apps.map { ($0.installation, InstallationCheckStatus.current) })
        let ascending = InventoryStatusOrder.comparator(ascending: true, statuses: statuses)
        let descending = InventoryStatusOrder.comparator(ascending: false, statuses: statuses)
        #expect(apps.sorted(by: ascending).map(\.name) == ["Alpha", "Beta", "Gamma"])
        #expect(apps.sorted(by: descending).map(\.name) == ["Alpha", "Beta", "Gamma"])
        #expect(!ascending(apps[0], apps[0]) && !descending(apps[0], apps[0]))
    }

    @Test("Descending flips two different statuses")
    func descendingFlipsStatuses() {
        let update = app("Update"), current = app("Current")
        let statuses = [update.installation: InstallationCheckStatus.updateAvailable, current.installation: .current]
        let descending = InventoryStatusOrder.comparator(ascending: false, statuses: statuses)
        #expect(descending(current, update))
        #expect(!descending(update, current))
    }

    @Test("An app with no status counts as not checked")
    func missingStatusIsNotChecked() {
        let known = app("A"), unknown = app("B")
        let statuses = [known.installation: InstallationCheckStatus.noSource]
        let ascending = InventoryStatusOrder.comparator(ascending: true, statuses: statuses)
        #expect(ascending(unknown, known))
    }
}
