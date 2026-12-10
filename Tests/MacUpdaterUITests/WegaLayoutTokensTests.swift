import SwiftUI
import Testing
@testable import WegaMacUpdater

/// R1 — the layout tokens the tool mini-band, pills, stat cards, primary buttons and the
/// menu-bar panel are built from. Each value is the one the mockups draw (`system-komponentow`
/// and the tool screens), so a change here is a change to the design, not a tuning knob.
@Suite("Layout tokens for the shared components")
struct WegaLayoutTokensTests {
    /// The window toolbar's height as the mockups draw it (`.tb`, 52 pt). The detail column is
    /// the window's height less this strip.
    private static let toolbarHeight: CGFloat = 52
    private static let tallWindowHeight: CGFloat = 800

    @Test func miniBandIsOneHundredTwelveWithHeadFortyEightAndCollapsesToFortyFourWithRadiusFourteen() {
        #expect(WegaLayout.miniBandHeight == 112)
        #expect(WegaLayout.miniBandRadius == 20)
        #expect(WegaLayout.miniBandHead == 48)
        #expect(WegaLayout.miniBandCollapsedHeight == 44)
        #expect(WegaLayout.miniBandCollapsedRadius == 14)
        #expect(WegaLayout.miniBandCollapsedHead < WegaLayout.miniBandCollapsedHeight)
    }

    @Test func updatesBandStaysOneHundredEightyEightAndTheCollapseThresholdLiesBetweenTheTwoWindowHeights() {
        let shortDetailHeight = WegaLayout.windowMinHeight - Self.toolbarHeight
        let tallDetailHeight = Self.tallWindowHeight - Self.toolbarHeight

        #expect(WegaLayout.bandHeight == 188)
        #expect(WegaLayout.miniBandCollapseThreshold > shortDetailHeight,
                "a 980×640 window must collapse the mini-band")
        #expect(WegaLayout.miniBandCollapseThreshold <= tallDetailHeight,
                "a 980×800 window must keep the expanded mini-band")
    }

    @Test func pillOutlineAndLedgeAreTwoPointsAndTheCircleLedgeMatchesThem() {
        #expect(WegaLayout.pillHeight > 0)
        #expect(WegaLayout.pillOutline == 2)
        #expect(WegaLayout.pillLedge == 2)
        #expect(WegaLayout.queueCircleLedge == WegaLayout.pillLedge)
    }

    @Test func primaryButtonLedgeSitsWithinThreeToFourPointsAndItsOutlineIsTwo() {
        #expect((3...4).contains(WegaLayout.primaryButtonLedge))
        #expect(WegaLayout.primaryButtonOutline == 2)
    }

    @Test func statCardRadiusMatchesTheCardRadiusTheMockupsDraw() {
        #expect(WegaLayout.statCardRadius == 12)
        #expect(WegaLayout.statCardRadius == WegaLayout.cardRadius)
    }

    @Test func menuBarPanelIsThreeHundredFortyWideWithRadiusFourteen() {
        #expect(WegaLayout.menuBarPanelWidth == 340)
        #expect(WegaLayout.menuBarPanelRadius == 14)
    }
}
