import Foundation
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Cofnij screen built from the shared pieces") @MainActor
struct RollbackScreenPinTests {
    private static func view() throws -> String {
        try PackageSourceLocator.read("Sources/MacUpdater/RollbackView.swift")
    }

    @Test func theBandSummarisesTheCopiesAndCarriesNoButton() throws {
        let view = try Self.view()
        let band = view[try #require(view.range(of: "ToolMiniBand(")).lowerBound...]
        #expect(band.prefix(400).contains("action: nil"), "undo is per row; the band has no honey button")
        #expect(view.contains("ToolMiniBandLayout.isCollapsed(availableHeight:"))
        #expect(view.contains(".wegaCompanionHidden("))
    }

    @Test func theUndoListLivesInItsOwnFile() throws {
        let support = try PackageSourceLocator.read("Sources/MacUpdater/UpdateViewSupport.swift")
        #expect(!support.contains("struct UndoUpdateSection"))
        let section = try PackageSourceLocator.read("Sources/MacUpdater/UndoUpdateSection.swift")
        #expect(section.contains("struct UndoUpdateSection: View"))
        #expect(section.contains("WegaFamilyRow("))
        #expect(section.contains("Button(tr(\"Cofnij\"))"), "every row keeps its own undo")
    }
}
