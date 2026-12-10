import AppKit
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
