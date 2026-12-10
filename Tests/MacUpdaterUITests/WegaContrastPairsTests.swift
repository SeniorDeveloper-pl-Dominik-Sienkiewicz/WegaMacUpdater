import Testing
@testable import WegaMacUpdater

/// R7 — WCAG AA for the pairs the Jedna Wega look draws, in light, dark and both
/// increased-contrast appearances, graded with UX-03's `WCAGColor` arithmetic.
///
/// The window and the card surface wrap system colours, so they are written here as the values
/// `windowBackgroundColor` and `controlBackgroundColor` resolve to (measured: both are #FFFFFF in
/// the light appearances and #1E1E1E in the dark ones), and the system label as its 85% alpha
/// laid over them, as `AdaptivePaletteTests` does.
@Suite("Wega contrast pairs")
struct WegaContrastPairsTests {
    struct Appearance: CustomTestStringConvertible, Sendable {
        let name: String
        let isDark: Bool
        let increasedContrast: Bool

        var testDescription: String { name }

        func pick(_ color: WegaAdaptiveColor) -> WCAGColor {
            color.components(isDark: isDark, increasedContrast: increasedContrast).wcag
        }

        var window: WCAGColor { WegaAdaptiveColor.Components(isDark ? 0x1E1E1E : 0xFFFFFF).wcag }
        var cardSurface: WCAGColor { WegaAdaptiveColor.Components(isDark ? 0x1E1E1E : 0xFFFFFF).wcag }

        /// `labelColor`: black at 85% in light, white at 85% in dark.
        func label(over background: WCAGColor) -> WCAGColor {
            WegaAdaptiveColor.Components(isDark ? 0xFFFFFF : 0x000000).wcag.blended(over: background, opacity: 0.85)
        }

        /// Body text: 4.5:1, and 7:1 for the pair macOS hands out under "Increase contrast".
        var textMinimum: Double { increasedContrast ? 7.0 : 4.5 }
    }

    static let appearances = [
        Appearance(name: "light", isDark: false, increasedContrast: false),
        Appearance(name: "dark", isDark: true, increasedContrast: false),
        Appearance(name: "light, increased contrast", isDark: false, increasedContrast: true),
        Appearance(name: "dark, increased contrast", isDark: true, increasedContrast: true),
    ]

    /// A label on a filled control must read at 4.5:1 in every appearance; the fill itself is a
    /// non-text control, 3:1 against the window.
    static let labelOnFillMinimum = 4.5
    static let fillMinimum = 3.0

    /// The status chips: `WegaBadgeVariant`'s foreground on its capsule tint (the same colour at
    /// the variant's opacity), and the provenance colours `WegaBadge(label:color:)` tints at 12%.
    struct Chip {
        let name: String
        let color: WegaAdaptiveColor
        let tint: Double
    }

    static let chips = [
        Chip(name: "brew", color: WegaPalette.honey, tint: 0.12),
        Chip(name: "appStore", color: WegaPalette.info, tint: 0.12),
        Chip(name: "manual", color: WegaPalette.danger, tint: 0.10),
        Chip(name: "success", color: WegaPalette.success, tint: 0.12),
        Chip(name: "danger", color: WegaPalette.danger, tint: 0.12),
        Chip(name: "info", color: WegaPalette.info, tint: 0.12),
        Chip(name: "provenance github/sparkle", color: WegaPalette.lavender, tint: 0.12),
        Chip(name: "provenance jetbrains", color: WegaPalette.coral, tint: 0.12),
    ]

    @Test("Text reads on the window and on the card surface", arguments: appearances)
    func textReadsOnTheWindowAndTheCardSurface(appearance: Appearance) {
        for (surfaceName, surface) in [("window", appearance.window), ("card", appearance.cardSurface)] {
            let label = appearance.label(over: surface)
            #expect(label.contrast(against: surface) >= appearance.textMinimum, "label on \(surfaceName)")
            for (name, color) in WegaPalette.foregroundRoles {
                let ratio = appearance.pick(color).contrast(against: surface)
                #expect(ratio >= appearance.textMinimum, "\(name) on \(surfaceName): \(ratio)")
            }
        }
    }

    @Test("Band text and secondary band text read on every gradient stop", arguments: appearances)
    func bandTextReadsOnEveryGradientStop(appearance: Appearance) {
        for stop in [WegaPalette.bandStart, WegaPalette.bandMid, WegaPalette.bandEnd] {
            for text in [WegaPalette.bandText, WegaPalette.bandSecondaryText] {
                let ratio = appearance.pick(text).contrast(against: appearance.pick(stop))
                #expect(ratio >= appearance.textMinimum, "\(ratio)")
            }
        }
    }

    @Test("Every chip colour reads on its capsule tint, on the window and the card", arguments: appearances)
    func everyChipColourReadsOnItsCapsuleTint(appearance: Appearance) {
        for surface in [appearance.window, appearance.cardSurface] {
            for chip in Self.chips {
                let foreground = appearance.pick(chip.color)
                let capsule = foreground.blended(over: surface, opacity: chip.tint)
                let ratio = foreground.contrast(against: capsule)
                #expect(ratio >= appearance.textMinimum, "\(chip.name): \(ratio)")
            }
        }
    }

    @Test("Labels read on the honey primary and the selection fill", arguments: appearances)
    func labelsReadOnTheHoneyPrimaryAndTheSelectionFill(appearance: Appearance) {
        let honey = appearance.pick(WegaPalette.honeyFill)
        let selection = appearance.pick(WegaPalette.selectionFill)

        #expect(WegaPalette.ink.wcag.contrast(against: honey) >= Self.labelOnFillMinimum)
        #expect(appearance.label(over: selection).contrast(against: selection) >= Self.labelOnFillMinimum)
    }

    @Test("The honey fill stands out from the window", arguments: appearances)
    func theHoneyFillStandsOutFromTheWindow(appearance: Appearance) {
        #expect(appearance.pick(WegaPalette.honeyFill).contrast(against: appearance.window) >= Self.fillMinimum)
    }
}
