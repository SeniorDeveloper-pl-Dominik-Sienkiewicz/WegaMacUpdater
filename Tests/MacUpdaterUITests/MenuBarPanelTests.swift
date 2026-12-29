import AppKit
import Foundation
import MacUpdaterCore
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// Jedna Wega R6 — the menu-bar item opens a 340 pt panel instead of a menu: the count, the
/// last check, up to five rows, the check and open buttons, the interval and the quit. The three
/// actions that lead somewhere else close the panel behind them; the two that change something
/// in place leave it open.
@Suite("Menu-bar panel") @MainActor
struct MenuBarPanelTests {
    private let longest = MenuBarOutdatedEntry(
        key: "m:/Applications/IntelliJ IDEA Ultimate.app", name: "IntelliJ IDEA Ultimate Early Access Program Edition",
        from: "2025.3.0.1", to: "2025.3.1.2", possibleSecurityFix: true)

    private func source(_ relativePath: String) throws -> String {
        try String(contentsOf: PackageSourceLocator.packageRoot().appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func agent(_ name: String, interval: CheckInterval? = nil) -> (MenuBarAgent, () -> Void) {
        let (defaults, teardown) = TestDefaults.isolated(name)
        if let interval { defaults.set(interval.rawValue, forKey: "wega.menubar.interval") }
        return (MenuBarAgent(defaults: defaults), teardown)
    }

    private func fitting(_ view: some View) -> CGSize {
        NSHostingView(rootView: view).fittingSize
    }

    @Test func thePanelIsThreeHundredFortyPointsWideInBothLanguages() {
        let (agent, teardown) = agent("menubar-panel-width")
        defer { teardown() }
        agent.windowRun = WindowRunStatus(completedUnits: 1, totalUnits: 4, isStopping: false)
        let rowWidth = WegaLayout.menuBarPanelWidth - 24
        for language in [AppLanguage.pl, .en] {
            withLanguage(language) {
                #expect(fitting(MenuBarPanel(agent: agent)).width == WegaLayout.menuBarPanelWidth, "\(language)")
                let row = fitting(MenuBarPanelRow(entry: longest).frame(width: rowWidth))
                #expect(row.width == rowWidth, "\(language): the longest row stays inside the panel")
                #expect(row.height < 60, "\(language): the longest row keeps to one name line and one detail line")
            }
        }
        #expect(WegaLayout.menuBarPanelRadius == 14)
    }

    @Test func eightUpdatesListFiveAndNameTheRest() {
        let entries = (1...8).map {
            MenuBarOutdatedEntry(key: "c:app\($0)", name: "App \($0)", from: "1", to: "2", possibleSecurityFix: false)
        }
        #expect(MenuBarPanel.maxListedApps == 5)
        #expect(entries.prefix(MenuBarPanel.maxListedApps).count == 5)
        withLanguage(.pl) { #expect(MenuBarPanel.overflowLine(total: entries.count) == "i jeszcze 3 w Wedze") }
        withLanguage(.en) { #expect(MenuBarPanel.overflowLine(total: entries.count) == "and 3 more in Wega") }
        let panel = try? source("Sources/MacUpdater/MenuBarPanel.swift")
        #expect(panel?.contains("ForEach(agent.outdatedEntries.prefix(Self.maxListedApps), id: \\.key)") == true)
        #expect(panel?.contains("Self.overflowLine(total: agent.outdatedEntries.count)") == true)
    }

    @Test func fiveOrFewerUpdatesHaveNoOverflowLine() {
        for total in [0, 1, 5] {
            #expect(MenuBarPanel.overflowLine(total: total) == nil, "\(total)")
        }
    }

    /// Moved from the menu's tests: the headline keeps today's wording, which is also the
    /// menu-bar icon's VoiceOver label.
    @Test func theHeadlineIsTheMenuBarStatusText() throws {
        let now = Date()
        withLanguage(.pl) {
            #expect(MenuBarStatusPresentation(count: 5, isChecking: false, failed: false, incomplete: false, lastCheck: now).statusText
                    == "5 aktualizacji dostępnych")
            #expect(MenuBarStatusPresentation(count: 3, isChecking: false, failed: false, incomplete: false, lastCheck: now, securityCount: 1).statusText
                    == trp("%@ aktualizacji dostępnych", 3) + " · " + trp("%@ z możliwą poprawką bezp.", 1))
            #expect(MenuBarStatusPresentation(count: 3, isChecking: false, failed: false, incomplete: true, lastCheck: now, securityCount: 1).statusText
                    == trp("%@ aktualizacji dostępnych", 3) + " · " + tr("skan niepełny") + " · "
                    + trp("%@ z możliwą poprawką bezp.", 1),
                    "the incomplete note comes before the nuance, as in the band")
            #expect(MenuBarStatusPresentation(count: 0, isChecking: false, failed: true, incomplete: true, lastCheck: now).statusText
                    == "Nie udało się sprawdzić")
        }
        withLanguage(.en) {
            #expect(MenuBarStatusPresentation(count: 5, isChecking: false, failed: false, incomplete: false, lastCheck: now).statusText
                    == "5 updates available")
            #expect(tr("Otwórz Wegę") == "Open Wega" && tr("Zakończ Wegę") == "Quit Wega")
        }
        let panel = try source("Sources/MacUpdater/MenuBarPanel.swift")
        #expect(panel.contains("Text(statusText)"))
        #expect(panel.contains(").statusText"))
    }

    /// Moved from the menu's tests: the ⚠︎ marks an update whose notes may describe a security fix.
    @Test func aPossibleSecurityFixRowCarriesTheMarker() {
        let slack = MenuBarOutdatedEntry(key: "m:/Applications/Slack.app", name: "Slack", from: "4.47", to: "4.48", possibleSecurityFix: true)
        let zoom = MenuBarOutdatedEntry(key: "c:zoom", name: "Zoom", from: nil, to: "6.0", possibleSecurityFix: false)
        #expect(MenuBarMenuCopy.entryTitle(slack) == "⚠︎ Slack 4.47 → 4.48")
        #expect(MenuBarMenuCopy.entryTitle(zoom) == "Zoom")
        withLanguage(.pl) {
            let marked = MenuBarPanelRow(entry: slack)
            #expect(marked.detail == "⚠︎ możliwa poprawka bezpieczeństwa")
            #expect(marked.icon == "shield.lefthalf.filled")
            #expect(marked.versions == "4.47 → 4.48")
            let plain = MenuBarPanelRow(entry: zoom)
            #expect(!plain.detail.contains("⚠︎") && plain.icon == "app")
            #expect(plain.versions == "→ 6.0")
        }
        withLanguage(.en) { #expect(MenuBarPanelRow(entry: slack).detail == "⚠︎ possible security fix") }
    }

    /// The panel stays open after an action that changes something in place, and closes after
    /// one that leads to the window or starts a check.
    @Test func theThreeLeavingActionsCloseThePanelAndTheOthersDoNot() throws {
        let panel = try source("Sources/MacUpdater/MenuBarPanel.swift")
        func body(after marker: String, length: Int = 320) throws -> Substring {
            let start = try #require(panel.range(of: marker), "\(marker)")
            return panel[start.upperBound...].prefix(length)
        }
        #expect(try body(after: "Button(tr(\"Otwórz Wegę\"))").contains("dismiss()"))
        #expect(try body(after: "private func reveal(_ entry: MenuBarOutdatedEntry)").contains("dismiss()"))
        #expect(try body(after: "Button(MenuBarMenuCopy.checkTitle(").contains("dismiss()"))
        #expect(!(try body(after: "Button(run.stopLabel)", length: 120)).contains("dismiss()"))
        #expect(!(try body(after: "Picker(tr(\"Sprawdzaj automatycznie\")", length: 260)).contains("dismiss()"))
        #expect(panel.contains("@State private var dismiss = MenuBarPanelDismiss()"))
        #expect(panel.contains(".background(MenuBarPanelWindowReader(dismiss: dismiss))"))
        #expect(!panel.contains("\\.dismiss"), "the environment's dismiss is not verified on a running macOS 26 build")
    }

    /// The helper closes the window it was handed by the window reader, and nothing else.
    @Test func theDismissClosesTheWindowTheReaderFound() {
        let dismiss = MenuBarPanelDismiss()
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 40, height: 40),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: Color.clear.background(MenuBarPanelWindowReader(dismiss: dismiss)))
        window.orderFrontRegardless()
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(dismiss.window === window)
        dismiss()
        #expect(!window.isVisible)
    }

    @Test func theStopAndTheNextAttemptAppearWhenTheAgentReportsThem() {
        let (scheduled, teardownScheduled) = agent("menubar-panel-scheduled", interval: .every6Hours)
        let (off, teardownOff) = agent("menubar-panel-off", interval: .off)
        defer { teardownScheduled(); teardownOff() }
        withLanguage(.pl) {
            let withoutNext = fitting(MenuBarPanel(agent: off)).height
            #expect(fitting(MenuBarPanel(agent: scheduled)).height > withoutNext, "the next attempt adds a line")
            off.windowRun = WindowRunStatus(completedUnits: 1, totalUnits: 4, isStopping: false)
            #expect(fitting(MenuBarPanel(agent: off)).height > withoutNext, "a window run adds its stop button")
        }
    }

    /// The plugins row is a card under the updates: with two newer plugins the panel is taller
    /// than with none, and it keeps its width in both languages.
    @Test func thePanelIsTallerWithTwoNewerPluginsAndAsWideInBothLanguages() {
        let (agent, teardown) = agent("menubar-panel-plugins-row")
        defer { teardown() }
        for language in [AppLanguage.pl, .en] {
            withLanguage(language) {
                let none = fitting(MenuBarPanel(agent: agent))
                let two = fitting(MenuBarPanel(agent: agent, newerPlugins: 2))
                #expect(two.height > none.height, "\(language): the row adds its card")
                #expect(none.width == WegaLayout.menuBarPanelWidth && two.width == WegaLayout.menuBarPanelWidth,
                        "\(language): the row keeps the panel's width")
            }
        }
    }

    /// The row belongs to the updates: a check or an update run in their place hides it with them.
    @Test func theRowIsHiddenWhileACheckOrAnUpdateRunTakesThePlaceOfTheUpdates() {
        let (agent, teardown) = agent("menubar-panel-plugins-row-busy")
        defer { teardown() }
        withLanguage(.pl) {
            #expect(fitting(MenuBarPanel(agent: agent, newerPlugins: 2)).height > fitting(MenuBarPanel(agent: agent)).height,
                    "the row shows while the updates show")
            agent.setWindowScanRunning(true)
            #expect(fitting(MenuBarPanel(agent: agent, newerPlugins: 2)).height == fitting(MenuBarPanel(agent: agent)).height,
                    "a window check hides the row")
            agent.setWindowScanRunning(false)
            agent.windowRun = WindowRunStatus(completedUnits: 1, totalUnits: 4, isStopping: false)
            #expect(fitting(MenuBarPanel(agent: agent, newerPlugins: 2)).height == fitting(MenuBarPanel(agent: agent)).height,
                    "an update run hides the row")
        }
    }
}
