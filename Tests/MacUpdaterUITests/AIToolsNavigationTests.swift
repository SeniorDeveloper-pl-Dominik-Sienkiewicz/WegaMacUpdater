import AppKit
import Foundation
import MacUpdaterCore
import Observation
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// Requirements 33, 34, 43, 44, 48, 53 and 55: how „Narzędzia AI” is reached, when it is hidden,
/// and that the window, Settings and the menu bar read one store.
@Suite("AI Tools in the window") @MainActor
struct AIToolsNavigationTests {
    private struct Situation {
        let setting: Bool?
        let probe: AIToolsProbe
        let isVisible: Bool
    }

    private static let situations = [
        Situation(setting: nil, probe: .listOnly, isVisible: true),
        Situation(setting: false, probe: .commandAndList, isVisible: true),
        Situation(setting: true, probe: .nothing, isVisible: true),
        Situation(setting: nil, probe: .nothing, isVisible: false),
        Situation(setting: false, probe: .nothing, isVisible: false),
    ]

    private static let twoNewer = AIToolsSamples.result(plugins: [
        AIToolsSamples.plugin(name: "formatter", comparison: .newer),
        AIToolsSamples.plugin(name: "reviewer", comparison: .newer),
        AIToolsSamples.plugin(name: "notes"),
    ])

    @Test func aHiddenSectionLeavesTheSidebarTheMenuKeyAndThePaletteTogether() {
        for situation in Self.situations {
            let wega = AIToolsStoreFixture(setting: situation.setting, probe: situation.probe)
            defer { wega.tearDown() }
            let isVisible = AIToolsWindowFacts(wega.store).isVisible
            let comment: Comment = "\(String(describing: situation.setting)), found: \(situation.probe.isFound)"

            #expect(isVisible == situation.isVisible, comment)
            #expect((AIToolsWindowFacts(wega.store).sidebarCount != nil) == situation.isVisible, comment)
            #expect((WegaMenuNavigation.shiftedNine(aiToolsVisible: isVisible) != nil) == situation.isVisible, comment)

            var palette = PaletteCursor(aiToolsVisible: isVisible)
            #expect(palette.results.contains(.show(.aiTools)) == situation.isVisible, "before any input, \(comment)")
            palette.query = "narzedzia ai"
            #expect(palette.results == (situation.isVisible ? [.show(.aiTools)] : []), "after typing, \(comment)")
        }
    }

    @Test func aSelectedSectionThatIsOrBecomesHiddenGivesWayToTheFirstScreen() {
        let savedEarlier = WindowModel(selection: .aiTools, aiToolsVisible: false)
        let window = host(RedirectedWindow(model: savedEarlier))
        defer { window.close() }
        pump(window) { savedEarlier.selection == .initial }
        #expect(savedEarlier.selection == .initial, "a selection saved while the section was visible")

        // The first screen is on, so the screen shown does not change when the hidden one is asked for.
        savedEarlier.selection = .aiTools
        pump(window) { savedEarlier.selection == .initial }
        #expect(savedEarlier.selection == .initial, "a hidden section asked for from outside")

        let open = WindowModel(selection: .aiTools, aiToolsVisible: true)
        let openWindow = host(RedirectedWindow(model: open))
        defer { openWindow.close() }
        #expect(open.selection == .aiTools, "a visible section stays")
        open.aiToolsVisible = false
        pump(openWindow) { open.selection == .initial }
        #expect(open.selection == .initial, "a section that becomes hidden")

        for selection in SidebarSelection.allCases where selection != .aiTools {
            #expect(selection.reachable(aiToolsVisible: false) == selection)
        }
    }

    @Test func theRowStandsUnderTheAppListWithTheNumberAndIsNotThereWhenHidden() throws {
        let hidden = try SidebarProbe(selection: .inventory, newerPlugins: nil)
        let shown = try SidebarProbe(selection: .inventory, newerPlugins: 0)
        defer { hidden.close(); shown.close() }
        #expect(shown.rowCount == hidden.rowCount + 1, "one row more than without the section")

        let section = try SidebarProbe(selection: .aiTools, newerPlugins: 0)
        let history = try SidebarProbe(selection: .history, newerPlugins: 0)
        let numbered = try SidebarProbe(selection: .aiTools, newerPlugins: 2)
        defer { section.close(); history.close(); numbered.close() }
        #expect(section.selectedRow == shown.selectedRow + 1, "directly under the app list")
        #expect(history.selectedRow == section.selectedRow + 1)

        #expect(numbered.selectedRowHasTrailingContent)
        #expect(!section.selectedRowHasTrailingContent, "no number at zero")
    }

    @Test func voiceOverReadsTheNumberWithItsMeaning() {
        withLanguage(.pl) {
            #expect(SidebarBadgeCopy.aiToolsLabel(newerPlugins: 2) == "Narzędzia AI, 2 pluginy z nowszą wersją")
            #expect(SidebarBadgeCopy.aiToolsLabel(newerPlugins: 0) == "Narzędzia AI")
        }
        withLanguage(.en) {
            #expect(SidebarBadgeCopy.aiToolsLabel(newerPlugins: 1) == "AI Tools, 1 plugin with a newer version")
        }
    }

    @Test func shiftCommandNineOpensTheSectionAndTheOldKeysStay() {
        #expect(WegaMenuNavigation.shiftedNine(aiToolsVisible: true) == .aiTools)
        #expect(WegaMenuNavigation.aiToolsShortcut == KeyboardShortcut("9", modifiers: [.command, .shift]))
        #expect(WegaMenuNavigation.numberedDestinations == [
            .updates(.all), .migration, .inventory, .rollback, .uninstall, .cleanup, .logs, .history, .rules, .schedule,
        ])
        #expect(WegaMenuNavigation.shiftedZero == .sources)
    }

    @Test func theSidePanelNeedsAListAndEveryClickOnARowOpensIt() async {
        let wega = AIToolsStoreFixture()
        defer { wega.tearDown() }
        #expect(!SidebarSelection.aiTools.offersInspector(aiToolsHasList: AIToolsWindowFacts(wega.store).hasList))
        await wega.check(.result(Self.twoNewer))
        #expect(SidebarSelection.aiTools.offersInspector(aiToolsHasList: AIToolsWindowFacts(wega.store).hasList))

        for hasList in [false, true] {
            #expect(SidebarSelection.updates(.cli).offersInspector(aiToolsHasList: hasList))
            #expect(SidebarSelection.inventory.offersInspector(aiToolsHasList: hasList))
            #expect(!SidebarSelection.logs.offersInspector(aiToolsHasList: hasList))
        }

        var chosen: AIToolsPluginID?
        var isPanelOpen = false
        let rows = Binding { chosen } set: { chosen = $0 }
            .opening(Binding { isPanelOpen } set: { isPanelOpen = $0 })
        let plugin = Self.twoNewer.plugins[0].id
        rows.wrappedValue = plugin
        #expect(chosen == plugin && isPanelOpen)
        isPanelOpen = false
        rows.wrappedValue = plugin
        #expect(isPanelOpen, "a click on the row already chosen opens a closed panel again")
        isPanelOpen = false
        rows.wrappedValue = nil
        #expect(chosen == nil && !isPanelOpen, "a plugin that is gone opens nothing")
    }

    @Test func theMenuBarRowTakesTheWindowToTheSection() {
        let (defaults, tearDown) = TestDefaults.isolated("ai-tools-menu-bar-row")
        defer { tearDown() }
        let router = NotificationRouter(defaults: defaults)
        var opened = 0
        router.activateApp = {}
        router.findMainWindow = { nil }
        router.openMainWindow = { opened += 1 }

        let panel = MenuBarPanel(agent: MenuBarAgent(defaults: defaults), newerPlugins: 2, openPlugins: router.openAITools)
        panel.openPlugins()

        #expect(defaults.string(forKey: SidebarSelection.storageKey) == "aiTools")
        #expect(SidebarSelection(rawValue: "aiTools") == .aiTools, "the window reads the same name back")
        #expect(opened == 1)
    }

    @Test func theWindowSettingsAndTheMenuBarReadOneStore() async throws {
        let wega = AIToolsStoreFixture()
        defer { wega.tearDown() }
        await wega.check(.result(Self.twoNewer))
        let facts = AIToolsWindowFacts(wega.store)
        #expect(facts == AIToolsWindowFacts(isVisible: true, newerPlugins: 2, hasList: true))
        withLanguage(.pl) {
            #expect(SidebarBadgeCopy.aiToolsLabel(newerPlugins: facts.sidebarCount ?? 0) == "Narzędzia AI, 2 pluginy z nowszą wersją")
            #expect(iconText(facts) == "Aplikacje są aktualne")
        }

        AIToolsSettingsCard.switchBinding(for: wega.store).wrappedValue = false

        let off = AIToolsWindowFacts(wega.store)
        #expect(off == AIToolsWindowFacts(isVisible: true, newerPlugins: 0, hasList: false))
        withLanguage(.pl) { #expect(iconText(off) == "Wszystko aktualne") }

        // A second reader of the live store would be a second truth, and a test would read a real profile.
        let liveStore = "AIToolsStore" + ".shared"
        #expect(try filesNaming(liveStore, below: "Sources") == ["MacUpdaterApp.swift"])
        #expect(try filesNaming(liveStore, below: "Tests").isEmpty)
        let app = try PackageSourceLocator.read("Sources/MacUpdater/MacUpdaterApp.swift")
        #expect(app.components(separatedBy: ".environment(aiTools)").count == 3, "the window and Settings")
        #expect(app.components(separatedBy: "newerPlugins: plugins.newerPlugins").count == 3, "the panel and the text at the icon")
    }

    // MARK: - Helpers

    private func iconText(_ facts: AIToolsWindowFacts) -> String {
        MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false,
                                  lastCheck: AIToolsSamples.checkedAt, newerPlugins: facts.newerPlugins).statusText
    }

    private func filesNaming(_ text: String, below folder: String) throws -> [String] {
        let root = PackageSourceLocator.packageRoot().appendingPathComponent(folder)
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return try files.filter { $0.pathExtension == "swift" }
            .filter { try String(contentsOf: $0, encoding: .utf8).contains(text) }
            .map(\.lastPathComponent)
    }
}

// MARK: - Hosting

/// The selection and the visibility as the window gets them: from storage and from the store.
@MainActor @Observable
private final class WindowModel {
    var selection: SidebarSelection
    var aiToolsVisible: Bool

    init(selection: SidebarSelection, aiToolsVisible: Bool) {
        self.selection = selection
        self.aiToolsVisible = aiToolsVisible
    }
}

private struct RedirectedWindow: View {
    @Bindable var model: WindowModel

    var body: some View {
        Color.clear.modifier(HiddenSectionRedirect(selection: $model.selection, aiToolsVisible: model.aiToolsVisible))
    }
}

/// The real sidebar in a window off the screen, read through the table AppKit draws it with.
@MainActor
private struct SidebarProbe {
    private let window: NSWindow
    private let table: NSTableView

    init(selection: SidebarSelection, newerPlugins: Int?) throws {
        let window = host(SidebarList(
            selection: .constant(selection), appsBadge: 0, cliBadge: 0, securityBadge: 0, logsErrorBadge: 0,
            rollbackBadge: 0, newerPlugins: newerPlugins, updateActivity: .idle, wegaState: .forTab(.update),
            lastCheck: nil, quip: nil
        ), width: WindowColumnLayout.sidebarWidth, height: 700)
        pump(window) { firstTable(in: window.contentView)?.selectedRow ?? -1 >= 0 }
        self.window = window
        table = try #require(firstTable(in: window.contentView))
    }

    var rowCount: Int { table.numberOfRows }
    var selectedRow: Int { table.selectedRow }

    /// Whether the last fifth of the selected row shows anything but its background.
    var selectedRowHasTrailingContent: Bool {
        let row = table.rect(ofRow: table.selectedRow)
        let area = NSRect(x: row.maxX - row.width / 5, y: row.minY + 6, width: row.width / 5 - 14, height: row.height - 12)
        guard let image = table.bitmapImageRepForCachingDisplay(in: area) else { return false }
        table.cacheDisplay(in: area, to: image)
        let first = image.colorAt(x: 0, y: 0)
        return (0..<image.pixelsHigh).contains { y in
            (0..<image.pixelsWide).contains { x in image.colorAt(x: x, y: y) != first }
        }
    }

    func close() { window.close() }
}

@MainActor
private func firstTable(in view: NSView?) -> NSTableView? {
    if let table = view as? NSTableView { return table }
    return view?.subviews.lazy.compactMap { firstTable(in: $0) }.first
}

@MainActor
private func host(_ view: some View, width: CGFloat = 40, height: CGFloat = 40) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view.frame(width: width, height: height))
    window.orderFrontRegardless()
    window.contentView?.layoutSubtreeIfNeeded()
    return window
}

/// Runs the run loop, at most 200 turns of 10 ms, until `done` holds. Synchronous on purpose, as
/// `RunLoop.run(until:)` is unavailable from async contexts.
@MainActor
private func pump(_ window: NSWindow, until done: () -> Bool) {
    for _ in 0..<200 where !done() {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
}
