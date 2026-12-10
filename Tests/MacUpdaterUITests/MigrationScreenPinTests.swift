import Foundation
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Do Homebrew screen built from the shared pieces") @MainActor
struct MigrationScreenPinTests {
    private static func view() throws -> String {
        try PackageSourceLocator.read("Sources/MacUpdater/MigrationView.swift")
    }

    @Test func theScreenOpensWithTheMiniBandAndItsScanButton() throws {
        let view = try Self.view()
        #expect(view.contains("ToolMiniBand("))
        #expect(view.contains("ToolMiniBandLayout.isCollapsed(availableHeight:"))
        #expect(view.contains("ToolMiniBandAction(title:"))
        #expect(view.contains("tr(\"Skanuj /Applications\")"))
        #expect(view.contains("tr(\"Skanuj ponownie\")"))
        #expect(view.contains("WegaFamilyRow("))
        #expect(view.contains(".wegaCompanionHidden("))
    }

    @Test func theScanNoLongerDrawsTheSniffingSceneOrAHandmadeBigButton() throws {
        let view = try Self.view()
        #expect(!view.contains("SniffingScene("))
        #expect(!view.contains("WegaFull("))
        #expect(!view.contains(".borderedProminent"), "the honey button lives in the band")
    }

    @Test func theMigrationConfirmationIsTheStandardSheetAndNotRed() throws {
        let view = try Self.view()
        let sheet = view[try #require(view.range(of: "private struct MigrationConfirmSheet")).lowerBound...]
        let end = sheet.range(of: "private struct MigrationLogView")?.lowerBound ?? sheet.endIndex
        let body = sheet[..<end]
        #expect(body.contains("WegaConfirmationSheet("))
        #expect(body.contains("role: .standard"))
        #expect(!body.contains("role: .destructive"))
        #expect(!body.contains("wegaDanger"))
    }
}
