import AppKit
import MacUpdaterCore
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// Jedna Wega R2 — a tool screen that is empty or scanning already shows Wega, so the sidebar's
/// card steps aside. It is hidden, never removed: the card keeps its fixed-height bottom safe
/// area, because a sidebar whose geometry moved during a scan once sent AppKit into an unbounded
/// constraint loop (`ab7073b`).
@Suite("Wega companion visibility")
@MainActor
struct WegaCompanionVisibilityTests {
    /// Stage 1 changes nothing on screen: unless a screen asks, the card is drawn.
    @Test func theCardIsDrawnByDefault() {
        let content = WegaCompanionCardContent(
            presentation: WegaCompanionPresentation(state: .forTab(.update), quip: nil, lastCheck: nil)
        )
        let sidebar = SidebarList(
            selection: .constant(.initial), appsBadge: 0, cliBadge: 0, securityBadge: 0, logsErrorBadge: 0,
            rollbackBadge: 0, updateActivity: .idle, wegaState: .forTab(.update), lastCheck: nil, quip: nil
        )

        #expect(content.isHidden == false)
        #expect(sidebar.companionHidden == false)
    }

    @Test func aHiddenCardKeepsItsHeight() {
        #expect(height(of: card(isHidden: true)) > 0)
        #expect(height(of: card(isHidden: true)) == height(of: card(isHidden: false)))
    }

    /// A headless hosting view exposes no accessibility children, and an offscreen render of the
    /// glass card is not reliable, so "not drawn" is pinned on the card's own modifiers: hidden
    /// draws at zero opacity, leaves the accessibility tree and takes no clicks.
    @Test func aHiddenCardIsNotDrawnHeardOrClicked() throws {
        let card = try PackageSourceLocator.read("Sources/MacUpdater/WegaCompanionCard.swift")
        let content = try #require(card.range(of: "struct WegaCompanionCardContent: View")).lowerBound
        let end = try #require(card.range(of: "private func playLoop()")).lowerBound
        let body = card[content..<end]

        #expect(body.contains(".opacity(isHidden ? 0 : 1)"))
        #expect(body.contains(".allowsHitTesting(!isHidden)"))
        #expect(body.contains(".accessibilityHidden(isHidden)"))
        #expect(card.contains("isHidden: hidden"), "the live card passes its flag to the drawing")
    }

    @Test func theSidebarKeepsItsSizeWithTheCardHiddenOrShown() {
        let shown = NSHostingView(rootView: sidebar(companionHidden: false)).fittingSize
        let hidden = NSHostingView(rootView: sidebar(companionHidden: true)).fittingSize

        #expect(hidden == shown)
    }

    @Test func toolScreensReportHiddenWithOr() {
        var value = WegaCompanionHiddenKey.defaultValue
        #expect(value == false, "visible unless a screen asks")
        WegaCompanionHiddenKey.reduce(value: &value) { true }
        WegaCompanionHiddenKey.reduce(value: &value) { false }
        #expect(value == true, "one screen asking is enough")
    }

    // MARK: - R4.7: which tool states hide the card

    /// Porządki: the band's own Wega sniffs during a scan and the clean result shows the large
    /// head, so the card steps aside for both and comes back for the list.
    @Test func porzadkiHidesTheCardWhileEmptyOrScanning() {
        let selection = CleanupSelection(pill: .tools)
        func content(progress: String?, empty: String?) -> CleanupBandContent {
            CleanupBandContent(selection: selection, selectable: [], progress: progress, emptySummary: empty)
        }
        #expect(content(progress: "Skanuję…", empty: nil).hidesCompanion)
        #expect(content(progress: nil, empty: "Nic do sprzątnięcia").hidesCompanion)
        #expect(!content(progress: nil, empty: nil).hidesCompanion)
    }

    /// Odinstaluj also hides it on its scan failure: an error carries no Wega (R4.2).
    @Test func odinstalujHidesTheCardWhileEmptyScanningOrFailed() {
        func hides(_ state: UninstallListState) -> Bool {
            UninstallView.hidesCompanion(UninstallView.bandState(for: state))
        }
        #expect(hides(.loading))
        #expect(hides(.empty))
        #expect(hides(.scanFailed))
        #expect(!hides(.populated))
    }

    /// Spis draws a large head for every empty list, the filtered one included.
    @Test func spisHidesTheCardWhileEmptyOrScanning() {
        #expect(InventoryView.hidesCompanion(isScanning: true, empty: nil))
        #expect(InventoryView.hidesCompanion(isScanning: false, empty: .nothingRead))
        #expect(InventoryView.hidesCompanion(isScanning: false, empty: .noMatches))
        #expect(!InventoryView.hidesCompanion(isScanning: false, empty: nil))
    }

    @Test func doHomebrewHidesTheCardUntilItHasResults() {
        #expect(MigrationView.hidesCompanion(.ready))
        #expect(MigrationView.hidesCompanion(.scanning))
        #expect(!MigrationView.hidesCompanion(.results))
    }

    @Test func cofnijAndLogiHideTheCardOnlyWhenEmpty() {
        #expect(RollbackView.hidesCompanion(hasUndoableUpdates: false))
        #expect(!RollbackView.hidesCompanion(hasUndoableUpdates: true))
        #expect(LogsView.hidesCompanion(.noEntries))
        #expect(LogsView.hidesCompanion(.noFilterMatches))
        #expect(!LogsView.hidesCompanion(nil))
    }

    /// Each tool reports its own rule, and Updates reports nothing: its states keep the card.
    @Test func eachToolReportsItsRuleAndUpdatesNone() throws {
        let reports = [
            "CleanupView.swift": ".wegaCompanionHidden(content.hidesCompanion)",
            "UninstallView.swift": ".wegaCompanionHidden(Self.hidesCompanion(bandState))",
            "InventoryView.swift": ".wegaCompanionHidden(Self.hidesCompanion(isScanning: isScanning, empty: empty))",
            "MigrationView.swift": ".wegaCompanionHidden(Self.hidesCompanion(status))",
            "RollbackView.swift": ".wegaCompanionHidden(Self.hidesCompanion(hasUndoableUpdates: !scan.undoableUpdates.isEmpty))",
            "LogsView.swift": ".wegaCompanionHidden(Self.hidesCompanion(logEmptyReason("
        ]
        for (file, call) in reports {
            let source = try PackageSourceLocator.read("Sources/MacUpdater/" + file)
            #expect(source.contains(call), "\(file)")
            #expect(source.components(separatedBy: ".wegaCompanionHidden(").count == 2, "\(file): one report")
        }
        #expect(!(try PackageSourceLocator.read("Sources/MacUpdater/UpdateView.swift")).contains(".wegaCompanionHidden("))
    }

    private func card(isHidden: Bool) -> some View {
        WegaCompanionCardContent(
            presentation: WegaCompanionPresentation(state: .forTab(.update), quip: nil, lastCheck: nil),
            isHidden: isHidden
        )
        .frame(width: 220)
    }

    private func height(of view: some View) -> CGFloat {
        NSHostingView(rootView: view).fittingSize.height
    }

    private func sidebar(companionHidden: Bool) -> SidebarList {
        SidebarList(
            selection: .constant(.initial),
            appsBadge: 0,
            cliBadge: 0,
            securityBadge: 0,
            logsErrorBadge: 0,
            rollbackBadge: 0,
            updateActivity: .idle,
            wegaState: .forTab(.update),
            lastCheck: nil,
            quip: nil,
            companionHidden: companionHidden
        )
    }
}
