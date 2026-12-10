import AppKit
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// R2 — the shared confirmation sheet: a question, a calm explanation, the rows it acts on, an
/// optional danger note, "Anuluj" and one confirm button. Only the destructive role is red, and
/// the sheet carries no Wega and no joke.
@Suite("Wega confirmation sheet") @MainActor
struct WegaConfirmationSheetTests {
    private func source() throws -> String {
        try PackageSourceLocator.read("Sources/MacUpdater/WegaConfirmationSheet.swift")
    }

    @Test func onlyTheDestructiveRoleIsTintedRedAndTheStandardOneIsHoney() throws {
        let text = try source()
        #expect(text.components(separatedBy: ".tint(Color.wegaDanger)").count - 1 == 1, "one red button at most")

        let destructive = try #require(text.range(of: "case .destructive:"))
        let standard = try #require(text.range(of: "case .standard:"))
        let destructiveBranch = text[destructive.upperBound..<standard.lowerBound]
        let standardBranch = text[standard.upperBound...].prefix(400)
        #expect(destructiveBranch.contains(".tint(Color.wegaDanger)"))
        #expect(destructiveBranch.contains("role: .destructive"), "the red button is natively destructive")
        #expect(!standardBranch.contains("role: .destructive"))
        #expect(text.contains("Button(tr(\"Anuluj\"), role: .cancel, action: onCancel)"))
        #expect(standardBranch.contains("WegaPrimaryButtonStyle()"))
        #expect(!standardBranch.contains("wegaDanger"))
    }

    @Test func theSheetDrawsNoWega() throws {
        let text = try source()
        #expect(!text.contains("WegaHead("))
        #expect(!text.contains("WegaFull("))
    }

    @Test func theConfirmButtonCanBeDisabled() throws {
        #expect(try source().contains(".disabled(!isConfirmEnabled)"))
    }

    @Test(arguments: [WegaConfirmationRole.destructive, .standard])
    func theSheetLaysOutItsQuestionRowsNoteAndTwoButtons(role: WegaConfirmationRole) {
        withLanguage(.pl) {
            let sheet = WegaConfirmationSheet(
                title: "Odinstalować 2 aplikacje?",
                explanation: "Przeniosę je do Kosza razem z pozostałościami.",
                confirmTitle: "Przenieś do Kosza",
                role: role,
                dangerNote: "Zoom jest otwarty.",
                isConfirmEnabled: false,
                onCancel: {},
                onConfirm: {},
                content: { Text(verbatim: "Zoom") }
            )
            let host = NSHostingView(rootView: sheet)
            #expect(host.fittingSize.width <= 520)
            #expect(host.fittingSize.height > WegaLayout.pillHeight * 2)
        }
    }
}
