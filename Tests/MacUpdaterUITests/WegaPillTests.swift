import AppKit
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// The pill is a real `Button`, so the keyboard and the button trait stay the system's; the
/// selected trait and the hit target are what it adds.
@Suite("Wega pill") @MainActor
struct WegaPillTests {
    private func size(count: Int?, label: String = "App Store") -> CGSize {
        let host = NSHostingView(rootView: WegaPill(label: label, count: count, value: 1, selection: .constant(1)))
        return host.fittingSize
    }

    @Test func anActivePillCarriesTheSelectedTraitAndAnInactiveOneDoesNot() {
        #expect(WegaPillAccessibility.traits(isActive: true).contains(.isSelected))
        #expect(!WegaPillAccessibility.traits(isActive: false).contains(.isSelected))
    }

    @Test func aPillKeepsAtLeastA28ByA28HitTarget() {
        let short = size(count: nil, label: "A")
        #expect(short.width >= 28)
        #expect(short.height >= 28)
    }

    @Test func theCountIsRenderedBesideTheLabel() {
        #expect(size(count: 12).width > size(count: nil).width)
    }

    @Test func tappingThePillSelectsItsValue() {
        var picked = 0
        let binding = Binding(get: { picked }, set: { picked = $0 })
        #expect(WegaPill(label: "x", count: nil, value: 3, selection: binding).isActive == false)
        binding.wrappedValue = 3
        #expect(WegaPill(label: "x", count: nil, value: 3, selection: binding).isActive)
    }

    @Test func thePillIsAButtonDrawnWithTokensAndTheTypeScaleOnly() throws {
        let text = try PackageSourceLocator.read("Sources/MacUpdater/WegaPill.swift")
        #expect(text.contains("Button"))
        #expect(!text.contains("onTapGesture"))
        #expect(text.contains("WegaLayout.pillOutline") && text.contains("WegaLayout.pillLedge"))
        #expect(text.contains("Color.wegaCardSurface") && text.contains("Color.wegaHairline"))
        #expect(!text.replacingOccurrences(of: ".font(.wega(", with: "").contains(".font(."))
    }
}
