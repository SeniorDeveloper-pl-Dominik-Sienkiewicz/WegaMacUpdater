import Testing
@testable import WegaMacUpdater

@Suite("Wega quiet content surfaces")
struct WegaQuietSurfaceTests {
    @Test func headerBackgroundLeavesColorAvailableForSelectionAndAction() {
        let stops = [WegaPalette.bandStart, WegaPalette.bandMid, WegaPalette.bandEnd]
        for isDark in [false, true] {
            for increasedContrast in [false, true] {
                for stop in stops {
                    let color = stop.components(isDark: isDark, increasedContrast: increasedContrast)
                    let channels = [color.red, color.green, color.blue]
                    let spread = (channels.max() ?? 0) - (channels.min() ?? 0)
                    #expect(spread <= 0.10, "The header surface should have restrained chroma")
                }
            }
        }
    }
}
