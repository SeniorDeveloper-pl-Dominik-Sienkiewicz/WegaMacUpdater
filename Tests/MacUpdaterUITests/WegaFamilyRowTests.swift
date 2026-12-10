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

    @Test func aRowGivenAnAppBundleDrawsTheAppsOwnIconInTheSymbolsSlot() throws {
        let text = try PackageSourceLocator.read("Sources/MacUpdater/WegaFamilyRow.swift")
        #expect(text.contains("if let appIcon {"))
        #expect(text.contains("AppIcon(path: appIcon, size: Self.iconSize)"), "the Updates rows' icon view, not a new one")
        #expect(text.contains(".frame(width: Self.iconSize)"), "the symbol keeps the same slot")
        let symbol = NSHostingView(rootView: WegaFamilyRow(icon: "app", title: "Finder", detail: "15.0"))
        let bundle = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        let app = NSHostingView(rootView: WegaFamilyRow(icon: "app", title: "Finder", detail: "15.0", appIcon: bundle))
        #expect(app.fittingSize == symbol.fittingSize, "the app's icon fills the symbol's slot without moving the row")
    }

    @Test func odinstalujAndSpisRowsShowTheAppsOwnIconNotTheEmptyAppSymbol() throws {
        let uninstall = try PackageSourceLocator.read("Sources/MacUpdater/UninstallView.swift")
        #expect(!uninstall.contains("icon: protection == nil ? \"app\" : \"lock\""),
                "the bare app symbol read as a second, empty checkbox beside the selection circle")
        #expect(uninstall.contains("icon: \"lock\""), "a protected app keeps its lock")
        #expect(uninstall.contains("appIcon: protection == nil ? app.path : nil"))
        let inventory = try PackageSourceLocator.read("Sources/MacUpdater/InventoryView.swift")
        #expect(!inventory.contains("WegaFamilyRow(icon: \"app\", title: app.name, detail: detail)"))
        #expect(inventory.contains("WegaFamilyRow(icon: \"app\", title: app.name, detail: detail, appIcon: app.path)"))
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
