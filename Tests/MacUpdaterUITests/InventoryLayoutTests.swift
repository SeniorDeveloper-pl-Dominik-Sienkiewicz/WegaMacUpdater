import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Inventory table preferences") @MainActor
struct InventoryLayoutTests {
    @Test func reopeningRestoresColumnsDensityAndOrderingWithoutChangingSearch() {
        let (defaults, teardown) = TestDefaults.isolated("inventory-layout")
        defer { teardown() }
        let session = InventorySession(defaults: defaults)
        session.search = "Example"
        session.layout.showVersion = false
        session.layout.showBundleID = true
        session.layout.density = .compact
        session.layout.statusWidth = 210
        session.layout.versionWidth = 112
        session.order = .status
        session.sortAsc = false
        #expect(session.search == "Example")
        let reopened = InventorySession(defaults: defaults)
        #expect(reopened.layout == session.layout)
        #expect(reopened.search.isEmpty)
        reopened.layout = InventoryLayout()
        #expect(InventorySession(defaults: defaults).layout == InventoryLayout())
    }

    @Test func invalidSettingsDoNotTriggerDiskMeasurementOrHideColumns() {
        for value in ["", "damaged", "compact|false|true|nan|90|diskGrowth|false", "compact|false|true|160|90|unknown|false"] {
            #expect(InventoryLayout(saved: value) == InventoryLayout())
        }
        var layout = InventoryLayout()
        layout.order = .key(.diskGrowth)
        #expect(InventoryLayout(saved: layout.saved).order == .key(.diskGrowth))
    }

    @Test func wideScreenPreferencesYieldSpaceForNameAndActionsOnNarrowWindows() {
        var layout = InventoryLayout()
        layout.statusWidth = 290
        layout.versionWidth = 208
        let wide = layout.columns(width: 1100)
        let narrow = layout.columns(width: 540)
        #expect(wide.status > narrow.status)
        #expect(narrow.status >= 120)
        #expect(narrow.version >= 64)
        #expect(narrow.status + narrow.version <= 540 - 300)
        #expect(layout.columns(width: 350).stacked)
        layout.showVersion = false
        #expect(layout.columns(width: 740).version == 0)
        #expect(layout.columns(width: 1100).status == wide.status)
    }
}
