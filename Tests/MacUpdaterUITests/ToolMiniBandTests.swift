import AppKit
import MacUpdaterCore
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// R2 — the tool screens' mini-band: 112 pt with a 48 pt head, one line of 44 pt when the
/// detail column is short, one honey button or none, and no head when it reports a failure.
@Suite("Tool mini-band") @MainActor
struct ToolMiniBandTests {
    /// A 980 pt window with the 240 pt sidebar and the inspector at its ideal 340 pt leaves the
    /// detail column 400 pt; the list gutters leave the band 368 pt, the same width the update
    /// band is measured at.
    private static let narrowestBandWidth: CGFloat = 980 - 240 - 340 - 2 * WegaLayout.listGutter
    /// The window toolbar the detail column sits under (52 pt, `.tb` in the mockups).
    private static let toolbarHeight: CGFloat = 52

    private func band(collapsed: Bool, state: ToolMiniBandState = .calm, action: ToolMiniBandAction?) -> some View {
        ToolMiniBand(
            title: tr("Porządki"),
            summary: tr("Wszystko aktualne"),
            action: action,
            state: state,
            isCollapsed: collapsed
        )
        .frame(width: Self.narrowestBandWidth)
    }

    private var reviewAction: ToolMiniBandAction {
        ToolMiniBandAction(title: tr("Anuluj"), perform: {})
    }

    @Test(arguments: [AppLanguage.pl, .en])
    func theBandIsOneHundredTwelveExpandedAndFortyFourCollapsedAtTheNarrowestDetailWidth(language: AppLanguage) {
        withLanguage(language) {
            for state in [ToolMiniBandState.calm, .scanning(progress: 0.55), .scanning(progress: nil), .empty, .failed] {
                let expanded = NSHostingView(rootView: band(collapsed: false, state: state, action: reviewAction)).fittingSize
                let collapsed = NSHostingView(rootView: band(collapsed: true, state: state, action: reviewAction)).fittingSize
                #expect(expanded.height == WegaLayout.miniBandHeight, "\(language) \(state)")
                #expect(collapsed.height == WegaLayout.miniBandCollapsedHeight, "\(language) \(state)")
                #expect(expanded.width <= Self.narrowestBandWidth, "\(language) \(state)")
                #expect(collapsed.width <= Self.narrowestBandWidth, "\(language) \(state)")
            }
        }
    }

    @Test func theBandCollapsesInA640WindowAndStaysExpandedInAn800One() {
        #expect(ToolMiniBandLayout.isCollapsed(availableHeight: WegaLayout.windowMinHeight - Self.toolbarHeight))
        #expect(!ToolMiniBandLayout.isCollapsed(availableHeight: 800 - Self.toolbarHeight))
    }

    @Test func scanningDisablesTheButtonAndEveryOtherStateLeavesItToTheScreen() throws {
        let source = try PackageSourceLocator.read("Sources/MacUpdater/ToolMiniBand.swift")
        #expect(source.contains(".disabled(!state.allowsAction)"))
        #expect(!ToolMiniBandState.scanning(progress: 0.3).allowsAction)
        #expect(!ToolMiniBandState.scanning(progress: nil).allowsAction)
        for state in [ToolMiniBandState.calm, .empty, .failed] {
            #expect(state.allowsAction, "\(state)")
        }
    }

    /// The band's ideal width grows by exactly the honey button when it has an action, and by
    /// nothing when it has none, in both layouts.
    @Test func aMissingActionDrawsNoButton() {
        let action = reviewAction
        let button = idealWidth(Button(action.title) {}.buttonStyle(WegaPrimaryButtonStyle()))
        #expect(button > 0)
        for collapsed in [false, true] {
            let spacing: CGFloat = collapsed ? 8 : 14
            let with = idealWidth(unframedBand(collapsed: collapsed, action: action))
            let without = idealWidth(unframedBand(collapsed: collapsed, action: nil))
            #expect(abs(with - without - button - spacing) <= 1, "collapsed \(collapsed): \(with) vs \(without)")
        }
    }

    @Test func theFailedStateDrawsNoHeadAndTheOthersShowHowWegaFeels() throws {
        #expect(ToolMiniBandState.failed.headPose == nil)
        #expect(ToolMiniBandState.calm.headPose == .idle)
        #expect(ToolMiniBandState.empty.headPose == .idle)
        #expect(ToolMiniBandState.scanning(progress: nil).headPose == .sniff)

        let source = try PackageSourceLocator.read("Sources/MacUpdater/ToolMiniBand.swift")
        #expect(source.contains("if let pose = state.headPose"), "the head is drawn only when the state has a pose")
        #expect(!source.contains("WegaFull("))
    }

    private func unframedBand(collapsed: Bool, action: ToolMiniBandAction?) -> some View {
        ToolMiniBand(title: tr("Porządki"), summary: tr("Wszystko aktualne"), action: action, state: .calm, isCollapsed: collapsed)
    }

    private func idealWidth<V: View>(_ view: V) -> CGFloat {
        NSHostingView(rootView: view.fixedSize()).fittingSize.width
    }
}
