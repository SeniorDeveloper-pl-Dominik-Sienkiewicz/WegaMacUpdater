import Foundation
import Testing
import WegaTestSupport

/// Jedna Wega R4.7 — every tool screen is built the same way: a mini-band carries the screen's
/// Wega (calm, or sniffing while it scans), an empty result shows one large head, and an error is
/// a banner with no Wega at all. No screen draws its own sniffing scene, a full-body Wega or a
/// segmented picker.
@Suite("Tool screens follow one pattern")
struct ToolScreensPatternTests {
    private static let toolViews = [
        "Sources/MacUpdater/CleanupView.swift",
        "Sources/MacUpdater/UninstallView.swift",
        "Sources/MacUpdater/InventoryView.swift",
        "Sources/MacUpdater/MigrationView.swift",
        "Sources/MacUpdater/RollbackView.swift",
        "Sources/MacUpdater/LogsView.swift"
    ]

    /// The Porządki pills draw their own pages, so their files belong to the screen too.
    private static let screenFiles = toolViews + [
        "Sources/MacUpdater/CleanupFileReviewView.swift",
        "Sources/MacUpdater/CleanupInstallerReviewView.swift"
    ]

    @Test func everyToolScreenDrawsTheMiniBand() throws {
        for path in Self.toolViews {
            #expect(try PackageSourceLocator.read(path).contains("ToolMiniBand("), "\(path)")
        }
    }

    @Test func noToolScreenDrawsASniffingSceneAFullWegaOrASegmentedPicker() throws {
        for path in Self.screenFiles {
            let source = try PackageSourceLocator.read(path)
            #expect(!source.contains("SniffingScene("), "\(path): the band's sniffing head is the scan's only Wega")
            #expect(!source.contains("WegaFull("), "\(path): empty states draw a head, never the body")
            #expect(!source.contains(".pickerStyle(.segmented)"), "\(path): pills replace the segmented picker")
        }
    }

    /// A failed scan is an error, and errors carry no Wega: an `EmptyHero` with a failure title
    /// would put her face on it.
    @Test func noEmptyHeroCarriesAScanFailureTitle() throws {
        var heroes = 0
        for path in Self.screenFiles {
            for title in Self.emptyHeroTitles(in: try PackageSourceLocator.read(path)) {
                heroes += 1
                for failure in ["Nie udało", "nie udało", "nie powiódł", "Błąd", "błąd"] {
                    #expect(!title.contains(failure), "\(path): EmptyHero titled \(title)")
                }
            }
        }
        #expect(heroes >= 6, "sanity: the titles were really found")
    }

    /// The `title:` argument of each `EmptyHero(` call, up to the end of its line.
    private static func emptyHeroTitles(in source: String) -> [String] {
        source.components(separatedBy: "EmptyHero(").dropFirst().compactMap { call in
            guard let title = call.prefix(600).range(of: "title:") else { return nil }
            return String(call[title.upperBound...].prefix { $0 != "\n" })
        }
    }
}
