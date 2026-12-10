import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

/// The Spis aplikacji table header became a sort header (Nazwa, Stan, Wersja) with a "Sortuj"
/// menu for the rest, so no ordering the table offered may be lost on the way.
@Suite("Inventory sort reachability")
struct InventorySortReachabilityTests {
    private typealias Order = InventoryView.Order

    private func app(_ name: String) -> ApplicationInfo {
        ApplicationInfo(path: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleIdentifier: nil,
                        version: "1", installDate: nil, updateDate: nil, isManagedByBrew: false)
    }

    @Test func everySortKeyIsReachableFromTheHeaderOrTheSortMenu() {
        let offered = Order.header + Order.menu
        let keys = offered.compactMap { order -> InventorySortKey? in
            if case .key(let key) = order { return key }
            return nil
        }
        #expect(Set(keys) == Set(InventorySortKey.allCases))
        #expect(Set(offered).count == offered.count, "each ordering is offered once")
        #expect(Order.header.contains(.status))
    }

    @Test func theHeaderReadsNameStateAndVersionAndTheMenuTheRest() {
        withLanguage(.pl) {
            #expect(Order.header.map(\.label) == ["Nazwa", "Stan", "Wersja"])
            #expect(Order.menu.map(\.label) == ["Bundle ID", "Źródło", "Rozmiar", "Zmiana", "Aktualizacja"])
            #expect(tr("Sortuj") == "Sortuj")
        }
        withLanguage(.en) {
            #expect(Order.header.map(\.label) == ["Name", "State", "Version"])
            #expect(Order.menu.map(\.label) == ["Bundle ID", "Source", "Size", "Change", "Updated"])
            #expect(tr("Sortuj") == "Sort")
        }
    }

    @Test func diskKeysStillStartTheFootprintMeasurement() {
        let all = Order.header + Order.menu
        #expect(all.filter(\.measuresDisk) == [.key(.diskUsage), .key(.diskGrowth)])
        #expect(!Order.key(.diskUsage).initiallyAscending && !Order.key(.diskGrowth).initiallyAscending)
        #expect(Order.status.initiallyAscending && Order.key(.name).initiallyAscending)
    }

    @Test func stateOrdersTheListByCheckStatus() {
        let current = app("Alpha"), update = app("Beta"), failed = app("Gamma"), unknown = app("Delta")
        let statuses: [InstallationIdentity: InstallationCheckStatus] = [
            current.installation: .current, update.installation: .updateAvailable, failed.installation: .failed,
        ]
        let apps = [current, update, failed, unknown]
        let ascending = Order.status.sorted(apps, ascending: true, footprints: [:], changes: [:], statuses: statuses)
        #expect(ascending.map(\.name) == ["Beta", "Gamma", "Delta", "Alpha"])
        #expect(ascending.map(\.name) == apps.sorted(by: InventoryStatusOrder.comparator(ascending: true, statuses: statuses)).map(\.name))
        let descending = Order.status.sorted(apps, ascending: false, footprints: [:], changes: [:], statuses: statuses)
        #expect(descending.map(\.name) == ["Alpha", "Delta", "Gamma", "Beta"])
        let byName = Order.key(.name).sorted(apps, ascending: true, footprints: [:], changes: [:], statuses: statuses)
        #expect(byName.map(\.name) == ["Alpha", "Beta", "Delta", "Gamma"])
    }
}
