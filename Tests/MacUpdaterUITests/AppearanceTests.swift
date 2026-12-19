import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@MainActor
struct AppearanceTests {
    @Test func missingOrUnknownPreferenceLeavesBothSystemOverridesUnset() {
        let (defaults, teardown) = TestDefaults.isolated("appearance-fallback")
        defer { teardown() }
        #expect(WegaAppearance.stored(in: defaults) == .system)
        defaults.set("future-option", forKey: WegaAppearance.storageKey)
        let mode = WegaAppearance.stored(in: defaults)
        #expect(mode.colorScheme == nil)
        #expect(mode.nativeAppearance == nil)
    }

    @Test func switchingBackToSystemReleasesTheOverrideWithoutDiscardingMessageStyle() {
        let (defaults, teardown) = TestDefaults.isolated("appearance-reset")
        defer { teardown() }
        defaults.set(CompanionStyle.professional.rawValue, forKey: CompanionStyle.storageKey)
        for mode in [WegaAppearance.dark, .light, .system] {
            defaults.set(mode.rawValue, forKey: WegaAppearance.storageKey)
            let restored = WegaAppearance.stored(in: defaults)
            #expect(restored == mode)
            switch restored {
            case .dark:
                #expect(restored.colorScheme == .dark)
                #expect(restored.nativeAppearance?.name == .darkAqua)
            case .light:
                #expect(restored.colorScheme == .light)
                #expect(restored.nativeAppearance?.name == .aqua)
            case .system:
                #expect(restored.colorScheme == nil)
                #expect(restored.nativeAppearance == nil)
            }
        }
        #expect(defaults.string(forKey: CompanionStyle.storageKey) == CompanionStyle.professional.rawValue)
    }
}
