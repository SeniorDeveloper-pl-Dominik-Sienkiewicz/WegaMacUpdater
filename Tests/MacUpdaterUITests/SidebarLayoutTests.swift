import Foundation
import MacUpdaterCore
import SwiftUI
import Testing
@testable import WegaMacUpdater

@Suite("Window navigation and compact layout")
@MainActor
struct SidebarLayoutTests {
    @Test func theInspectorCanBorrowSidebarSpaceOnlyWhenNeeded() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let content = try String(contentsOf: root.appendingPathComponent("Sources/MacUpdater/ContentView.swift"), encoding: .utf8)
        #expect(content.contains("NavigationSplitView(columnVisibility:"))
        #expect(content.contains(".onGeometryChange("))
    }

    @Test func collapsedSectionsRevealTheDestinationEvenForFilteredUpdates() {
        for selection in SidebarSelection.allCases {
            var groups = SidebarGroups()
            for group in SidebarGroups.Group.allCases { groups[expanded: group] = false }
            #expect(groups.collapsed.count == 4)
            groups.reveal(selection)
            #expect(groups.collapsed.count == 3)
            #expect(!groups.collapsed.contains(selection.sidebarGroup))
            #expect(groups.collapsed.contains(.automation) == (selection != .rules && selection != .schedule))
        }
        #expect(SidebarSelection.updates(.cli).sidebarGroup == .library)
        #expect(SidebarSelection.inventory.sidebarGroup == .library)
        #expect(SidebarSelection.aiTools.sidebarGroup == .library)
        #expect(SidebarSelection.history.sidebarGroup == .library)
        #expect(SidebarSelection.sources.sidebarGroup == .diagnostics)
        #expect(SidebarSelection.logs.sidebarGroup == .diagnostics)
        #expect(SidebarSelection.migration.sidebarGroup == .management)
        #expect(SidebarSelection.rollback.sidebarGroup == .management)
    }

    @Test func compactWindowRestoresOnlyAnAutomaticallyHiddenSidebar() {
        #expect(WindowColumnLayout.threeColumnWidth > WegaLayout.windowMinWidth)
        #expect(WindowColumnLayout.threeColumnWidth < 1440)
        var layout = WindowColumnLayout()
        layout.adapt(compact: true, inspectorVisible: false)
        #expect(layout.visibility == .all)
        layout.adapt(compact: true, inspectorVisible: true)
        #expect(layout.visibility == .detailOnly)
        layout.adapt(compact: false, inspectorVisible: true)
        #expect(layout.visibility == .all)
        layout.adapt(compact: true, inspectorVisible: true)
        layout.adapt(compact: true, inspectorVisible: false)
        #expect(layout.visibility == .all)
        layout.userSelected(.detailOnly)
        layout.adapt(compact: true, inspectorVisible: true)
        layout.adapt(compact: false, inspectorVisible: false)
        #expect(layout.visibility == .detailOnly)
    }

    @Test func sectionNamesHaveIndependentEnglishLabels() {
        withLanguage(.en) {
            #expect(tr("Biblioteka") == "Library")
            #expect(tr("Zarządzanie") == "Management")
            #expect(tr("Automatyzacja") == "Automation")
            #expect(tr("Diagnostyka") == "Diagnostics")
        }
    }

    @Test func readingOrderAndKeyboardNumbersAreIndependent() {
        let rows = SidebarFocusPolicy.orderedSelections.filter { $0 == $0.sidebarRow }
        #expect(rows == [.updates(.all), .inventory, .aiTools, .history, .rollback, .migration, .uninstall, .cleanup, .rules, .schedule, .logs, .sources])
        #expect(WegaMenuNavigation.numberedDestinations == [
            .updates(.all), .migration, .inventory, .rollback, .uninstall, .cleanup, .logs, .history, .rules, .schedule,
        ])
    }
}
