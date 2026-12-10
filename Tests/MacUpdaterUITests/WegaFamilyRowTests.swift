import AppKit
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// One row look for every screen: each state draws its chip or bar, and only the dangerous
/// state reddens (the icon alone).
@Suite("Wega family row") @MainActor
struct WegaFamilyRowTests {
    @Test func normalAndSelectedRowsDrawNoChipAndNoBar() {
        for state in [WegaFamilyRowState.normal, .selected] {
            #expect(state.chip == nil)
            #expect(state.progress == nil)
        }
    }

    @Test func anInProgressRowDrawsAHoneyChipAndABar() throws {
        let state = WegaFamilyRowState.inProgress(chip: "aktualizuję", progress: 0.4)
        let chip = try #require(state.chip)
        #expect(chip.variant == .inProgress)
        #expect(chip.label == "aktualizuję")
        #expect(state.progress == 0.4)
    }

    @Test func anErrorRowDrawsACalmDangerChipWithItsSentenceAndNoBar() throws {
        let state = WegaFamilyRowState.failed("Nie udało się pobrać.")
        let chip = try #require(state.chip)
        #expect(chip.variant == .danger)
        #expect(chip.label == "Nie udało się pobrać.")
        #expect(state.progress == nil)
    }

    @Test func aCurrentRowDrawsASuccessChip() throws {
        let chip = try #require(WegaFamilyRowState.current("aktualna").chip)
        #expect(chip.variant == .success)
    }

    @Test func aDangerousRowReddensOnlyItsIcon() {
        #expect(WegaFamilyRowState.dangerous.iconTint == .wegaDanger)
        #expect(WegaFamilyRowState.dangerous.chip == nil)
        for state in [WegaFamilyRowState.normal, .selected, .failed("x"), .current("y"), .inProgress(chip: "z", progress: 0)] {
            #expect(state.iconTint != .wegaDanger)
        }
    }

    @Test func theCircleAppearsOnlyWhenASelectionBindingIsGiven() throws {
        let text = try PackageSourceLocator.read("Sources/MacUpdater/WegaFamilyRow.swift")
        #expect(text.contains("if let isChosen"))
        let plain = NSHostingView(rootView: WegaFamilyRow(icon: "app", title: "Slack", detail: "4.48", value: "1.0"))
        let chosen = NSHostingView(rootView: WegaFamilyRow(icon: "app", title: "Slack", detail: "4.48", value: "1.0", isChosen: .constant(true)))
        #expect(chosen.fittingSize.width > plain.fittingSize.width)
        #expect(plain.fittingSize.height >= WegaLayout.queueCircleSize)
    }

    @Test func theRowDrawsNoMaterialGlassOrShadow() throws {
        let text = try PackageSourceLocator.read("Sources/MacUpdater/WegaFamilyRow.swift")
        #expect(!text.contains(".glassEffect("))
        #expect(!text.contains("Material"))
        #expect(!text.contains(".shadow("))
        #expect(!text.replacingOccurrences(of: ".font(.wega(", with: "").contains(".font(."))
        #expect(text.contains(".queueRowSelection("))
    }
}
