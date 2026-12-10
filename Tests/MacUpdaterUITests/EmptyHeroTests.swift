import AppKit
import MacUpdaterCore
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// R2 — the empty state shows one large head, no body: a single Wega on the screen, which fits
/// the detail column of the smallest window.
@Suite("Head-only empty state") @MainActor
struct EmptyHeroTests {
    /// The detail column of a 980×640 window with the inspector open: 980 less the 240 pt
    /// sidebar and the 340 pt inspector, 640 less the 52 pt toolbar.
    private static let detailColumn = CGSize(width: 980 - 240 - 340, height: WegaLayout.windowMinHeight - 52)

    @Test func theEmptyStateDrawsAHeadAndNoBody() throws {
        let text = try PackageSourceLocator.read("Sources/MacUpdater/SharedViews.swift")
        let start = try #require(text.range(of: "struct EmptyHero: View"))
        let end = try #require(text.range(of: "// MARK: - Selection checkbox", range: start.upperBound..<text.endIndex))
        let hero = text[start.upperBound..<end.lowerBound]
        #expect(hero.contains("WegaHead("))
        #expect(!hero.contains("WegaFull("))
        #expect(!hero.contains("PlayfulWega("))
    }

    @Test(arguments: [AppLanguage.pl, .en])
    func theEmptyStateFitsTheDetailColumnOfTheSmallestWindow(language: AppLanguage) {
        withLanguage(language) {
            for compact in [false, true] {
                let hero = EmptyHero(
                    pose: .sleep,
                    title: tr("Wszystko aktualne"),
                    message: tr("Wega się zdrzemnie. Zajrzymy znowu za jakiś czas."),
                    action: AnyView(Button(tr("Anuluj")) {}.buttonStyle(WegaPrimaryButtonStyle())),
                    compact: compact,
                    playful: true
                )
                .frame(width: Self.detailColumn.width)
                let size = NSHostingView(rootView: hero).fittingSize
                #expect(size.height <= Self.detailColumn.height, "\(language) compact \(compact)")
                #expect(size.width <= Self.detailColumn.width, "\(language) compact \(compact)")
            }
        }
    }
}
