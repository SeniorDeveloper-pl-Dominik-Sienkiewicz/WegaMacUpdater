import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// R7 gap — the Do Homebrew command console draws near-white text on a translucent black
/// surface, so what is behind it is the window. The pair is graded over both window extremes.
@Suite("Console contrast")
struct ConsoleContrastTests {
    @Test("Console ink reads on the console surface over a white and a dark window", arguments: [UInt32(0xFFFFFF), UInt32(0x1E1E1E)])
    func consoleInkReadsOnTheConsoleSurface(window: UInt32) throws {
        let theme = try PackageSourceLocator.read("Sources/MacUpdater/WegaTheme.swift").filter { !$0.isWhitespace }
        #expect(theme.contains("wegaConsoleSurface=Color.black.opacity(0.85)"))
        #expect(theme.contains("wegaConsoleInk=Color.white.opacity(0.85)"))

        let background = WegaAdaptiveColor.Components(window).wcag
        let surface = WegaAdaptiveColor.Components(0x000000).wcag.blended(over: background, opacity: 0.85)
        let ink = WegaAdaptiveColor.Components(0xFFFFFF).wcag.blended(over: surface, opacity: 0.85)
        let ratio = ink.contrast(against: surface)
        #expect(ratio >= 7.0, "\(ratio)")
    }
}
