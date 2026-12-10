import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// The shared card shell: a card surface with a hairline edge and no shadow, a header with its
/// symbol in a honey tile, and a capsule badge with an in-progress variant.
@Suite("Wega card shell")
struct WegaCardShellTests {
    private func section(_ start: String, _ end: String) throws -> Substring {
        let text = try PackageSourceLocator.read("Sources/MacUpdater/SharedViews.swift")
        let from = try #require(text.range(of: start))
        let to = try #require(text.range(of: end, range: from.upperBound..<text.endIndex))
        return text[from.upperBound..<to.lowerBound]
    }

    @Test func theCardDrawsTheCardSurfaceAndAHairlineWithoutAShadow() throws {
        let card = try section("struct WegaCard<Content: View>", "// MARK: - WegaCardHeader")
        #expect(card.contains("Color.wegaCardSurface"))
        #expect(card.contains("Color.wegaHairline"))
        #expect(!card.contains(".shadow("))
    }

    @Test func theHeaderShowsItsSymbolInAHoneyTile() throws {
        let header = try section("struct WegaCardHeader<Trailing: View>", "// MARK: - AppIcon")
        #expect(header.contains("Color.wegaHoneyFill"))
        #expect(header.contains("Color.wegaInk"))
        #expect(header.contains("caption"))
    }

    @Test func theBadgeIsACapsuleWithAHoneyInProgressVariant() throws {
        let badge = try section("// MARK: - WegaBadge", "extension Provenance")
        #expect(badge.contains("Capsule()"))
        #expect(!badge.contains("RoundedRectangle(cornerRadius: 6)"))
        #expect(badge.contains("case inProgress"))
        #expect(badge.contains("case .inProgress"))
    }
}
