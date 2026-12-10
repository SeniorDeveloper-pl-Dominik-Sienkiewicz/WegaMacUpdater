import AppKit
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// The primary and secondary button styles draw the Wega look around a real `Button`, so the
/// accessibility button trait and keyboard activation stay the system's.
@Suite("Wega button styles") @MainActor
struct WegaButtonStylesTests {
    private func source() throws -> String {
        try PackageSourceLocator.read("Sources/MacUpdater/WegaButtonStyles.swift")
    }

    @Test func bothStylesAreButtonStylesSoTheTraitAndKeyboardActivationStaySystemOwned() throws {
        let text = try source()
        #expect(text.contains("struct WegaPrimaryButtonStyle: ButtonStyle"))
        #expect(text.contains("struct WegaSecondaryButtonStyle: ButtonStyle"))
        #expect(!text.contains("onTapGesture"), "a gesture would drop the button trait and the keyboard")
        #expect(!text.contains(".accessibilityRemoveTraits"))
    }

    @Test func thePrimaryDrawsPressedAndDisabledStates() throws {
        let text = try source()
        let primary = try #require(text.range(of: "struct WegaPrimaryButtonStyle"))
        let body = text[primary.upperBound...].prefix(2200)
        #expect(body.contains("@Environment(\\.isEnabled)"))
        #expect(body.contains("configuration.isPressed"))
        #expect(body.contains("Color.wegaHoneyFill"))
        #expect(body.contains("WegaLayout.primaryButtonOutline"))
        #expect(body.contains("WegaLayout.primaryButtonLedge"))
    }

    @Test func theSecondarySitsOnTheCardWithAHairline() throws {
        let text = try source()
        let secondary = try #require(text.range(of: "struct WegaSecondaryButtonStyle"))
        let body = text[secondary.upperBound...]
        #expect(body.contains("Color.wegaCardSurface"))
        #expect(body.contains("Color.wegaHairline"))
    }

    @Test func theStylesTakeFontsFromTheAliasAndUseNoGlassOrMaterial() throws {
        let text = try source()
        #expect(text.contains(".font(.wega("))
        #expect(!text.replacingOccurrences(of: ".font(.wega(", with: "").contains(".font(."))
        #expect(!text.contains("Material") && !text.contains(".glassEffect("))
    }

    @Test func aStyledButtonLaysOutWithItsLabelAndLedge() {
        for style in [AnyButtonStyle(WegaPrimaryButtonStyle()), AnyButtonStyle(WegaSecondaryButtonStyle())] {
            let host = NSHostingView(rootView: Button("Aktualizuj") {}.buttonStyle(style))
            #expect(host.fittingSize.width > 40)
            #expect(host.fittingSize.height >= WegaLayout.pillHeight)
        }
    }
}

private struct AnyButtonStyle: ButtonStyle {
    private let make: @MainActor (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
