import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Update table interaction")
@MainActor
struct UpdateTableInteractionTests {
    @Test func aSearchDistinguishesTwoInstallationsWithTheSameName() {
        let manual = ["A", "B"].map { directory in
            ManualOutdatedApp(name: "Example Editor", path: URL(fileURLWithPath: "/Preview/\(directory)/Editor.app"),
                              installedVersion: "1", availableVersion: "2", source: .sparkle)
        }
        let rows = UpdatesSearch.rows(items: [], visibleKeys: [], manual: manual, filter: .all, isSecurity: { _ in false })
        let editors = rows.filter { $0.name.hasPrefix("Example Editor") }
        #expect(editors.count == 2)
        #expect(Set(editors.map(\.name)).count == 2)
        #expect(Set(editors.map(\.key)) == ["m:/Preview/A/Editor.app", "m:/Preview/B/Editor.app"])
    }

    @Test func theScrollableListWiresSortingDisclosureAndSearchReveal() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/MacUpdater")
        let view = try String(contentsOf: root.appendingPathComponent("UpdateView.swift"), encoding: .utf8)
        let groups = try String(contentsOf: root.appendingPathComponent("UpdateView+ListGroupings.swift"), encoding: .utf8)
        let rows = try String(contentsOf: root.appendingPathComponent("UpdateViewSupport.swift"), encoding: .utf8)
        let detail = try String(contentsOf: root.appendingPathComponent("DetailColumn.swift"), encoding: .utf8)
        let inventory = try String(contentsOf: root.appendingPathComponent("InventoryView.swift"), encoding: .utf8)
        #expect(detail.contains("initialSearch: inventorySearch"))
        #expect(view.contains("onOpenInventoryMatch(query)"))
        #expect(inventory.contains("if let initialSearch { search = initialSearch; return }"))
        #expect(view.contains("UpdateTableHeader("))
        #expect(view.contains(".scrollTo("))
        #expect(groups.contains("table.ordered("))
        #expect(rows.contains(".focused($focusedMenuKey, equals: key)"))
        #expect(rows.contains("guard focusedMenuKey == nil else { return .ignored }"))
        #expect(view.contains("proxy.scrollTo(Optional(group), anchor: .top)"))
        #expect(rows.components(separatedBy: "if !disclosure.isCollapsed").count == 3)
        #expect(view.contains("if hiddenRuleCount > 0") && view.contains("UpdateEmptyState"))
    }

    @Test func sortingKeepsTiesStableAndMissingVersionsLastInEitherDirection() {
        let items = [
            OutdatedItem(key: "a:1", name: "Twin", from: "1.10", to: "2", kind: .appStore),
            OutdatedItem(key: "c:b", name: "Twin", from: "1.2", to: "2", kind: .cask),
            OutdatedItem(key: "n:c", name: "Beta", from: nil, to: nil, kind: .npm),
        ]
        var table = UpdateTableState()
        #expect(table.ordered(items) == items)
        table.sort(by: .installed)
        #expect(table.ordered(items).map(\.key) == ["c:b", "a:1", "n:c"])
        table.sort(by: .installed)
        #expect(table.ordered(items).map(\.key) == ["a:1", "c:b", "n:c"])
        table.sort(by: .name)
        #expect(table.ordered(items).map(\.key) == ["n:c", "a:1", "c:b"])
        table.sort(by: .available)
        #expect(table.ordered(items).map(\.key) == ["a:1", "c:b", "n:c"])
        table.sort(by: .rollback)
        #expect(table.ordered(items, protection: ["Twin": .protected]).first?.key == "c:b")
        table.sort(by: .source)
        #expect(table.ordered(items).count == 3)
    }

    @Test func collapsingNeverSilentlyQueuesRowsAndSearchingRestoresOneGroup() {
        let rows = [
            OutdatedItem(key: "c:x", name: "X", from: "1", to: "2", kind: .cask),
            OutdatedItem(key: "f:y", name: "Y", from: "1", to: "2", kind: .formula),
        ]
        var table = UpdateTableState()
        table.toggle(.apps)
        table.toggle(.needsYou)
        #expect(table.expandedItems(rows, grouping: .urgency).map(\.key) == ["f:y"])
        #expect(table.expandedItems(rows, grouping: .source) == rows)
        table.reveal(.apps)
        #expect(table.expandedItems(rows, grouping: .urgency) == rows)
        #expect(table.collapsed == [.needsYou])
        table.toggle(.formula)
        #expect(table.expandedItems(rows, grouping: .source).map(\.key) == ["c:x"])
    }

    @Test func sortingFiveHundredResultsPreservesSelectionAndInspection() {
        let scan = makeScanStoreRuntimeHarness(runner: ScanStoreRuntimeProcessRunner { _ in
            throw CancellationError()
        }).store
        scan.brewOutdated = BrewOutdated(formulae: (1...500).map {
            BrewOutdatedItem(name: "tool-\($0)", installedVersions: ["1"], currentVersion: "2")
        }, casks: [])
        scan.status = .results
        scan.selected = ["f:tool-2", "f:tool-500"]
        scan.inspectedKey = "f:tool-2"
        var table = UpdateTableState()
        table.sort(by: .name)
        table.sort(by: .name)
        let rows = table.ordered(scan.visibleItems(for: .all))
        #expect(rows.count == 500)
        #expect(rows.first?.key == "f:tool-500")
        #expect(rows.last?.key == "f:tool-1")
        #expect(Set(scan.updateTargets(for: .all).map(\.key)) == ["f:tool-2", "f:tool-500"])
        #expect(scan.inspectedKey == "f:tool-2")
        table.toggle(.cli)
        scan.selectAllVisible(filter: .all, expanded: Set(table.expandedItems(rows, grouping: .urgency).map(\.key)))
        #expect(scan.selected == ["f:tool-2", "f:tool-500"])
        UpdateFilterInteraction.apply(.attention, to: scan)
        #expect(scan.selected.isEmpty && scan.updateTargets(for: .attention).isEmpty)
    }

    @Test func incompleteChecksTakePrecedenceOverRulesAndAnEmptyList() {
        #expect(UpdateEmptyState.resolve(complete: false, hidden: 2) == .incomplete)
        #expect(UpdateEmptyState.resolve(complete: true, hidden: 2) == .hidden)
        #expect(UpdateEmptyState.resolve(complete: true, hidden: 0) == .current)
    }
}
