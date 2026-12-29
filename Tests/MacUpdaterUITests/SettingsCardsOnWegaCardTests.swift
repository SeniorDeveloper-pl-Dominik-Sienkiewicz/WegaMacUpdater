import Foundation
import Testing
import WegaTestSupport

/// Jedna Wega, stage 3 (R5) — the Settings cards share the app's card: `WegaCard` with a
/// `WegaCardHeader`, rows split by the system hairline, and honey switches from the scene's tint.
/// A restyle moves no setting, so the stored keys are pinned as well.
@Suite("Settings cards on the Wega card")
struct SettingsCardsOnWegaCardTests {
    private static let cardFiles = [
        "AIToolsSettingsCard", "BackgroundUpdateConsentSettingsCard", "CleanupProjectRootsSettingsCard", "CleanupTCCMapSettingsCard",
        "CrashReportingSettingsCard", "LaunchAtLoginSettingsCard", "LaunchSmokeTestSettingsCard",
        "NotificationsSettingsCard", "ResourceGateSettingsCard", "ScanDirectoriesSettingsCard",
        "TrustSettingsCard", "ReadinessCard",
    ]

    private static func source(_ name: String) throws -> String {
        try PackageSourceLocator.read("Sources/MacUpdater/\(name).swift")
    }

    @Test func everySettingsCardIsAWegaCardWithAWegaCardHeaderAndPlainHairlines() throws {
        for name in Self.cardFiles {
            let text = try Self.source(name)
            #expect(text.contains("WegaCard {"), "\(name) builds on WegaCard")
            #expect(text.contains("WegaCardHeader("), "\(name) has a WegaCardHeader")
            #expect(!text.contains("Divider().opacity"), "\(name) separates rows with the plain hairline")
        }
        #expect(!(try Self.source("ReadinessCard")).contains("WegaCallout"))
    }

    @Test func theSettingsSceneTintsItsSwitchesHoneyAndKeepsItsWindowShape() throws {
        let app = try Self.source("MacUpdaterApp")
        let scene = try #require(app.range(of: "Settings {")).lowerBound
        let end = try #require(app.range(of: "MenuBarExtra", range: scene..<app.endIndex)).lowerBound
        let settings = app[scene..<end]
        #expect(settings.contains(".tint(Color.wegaHoney)"))
        #expect(settings.contains(".windowResizability(.contentSize)"))
        #expect(settings.contains("SettingsView()"))
    }

    @Test func noSettingKeyIsAddedOrRemoved() throws {
        let keys = try Self.cardFiles.flatMap { name in
            try Self.source(name).split(separator: "\n").compactMap { line -> String? in
                guard let start = line.range(of: "@AppStorage(") else { return nil }
                return "\(name): " + line[start.upperBound...].trimmingCharacters(in: .whitespaces)
            }
        }
        #expect(keys == [
            "CleanupTCCMapSettingsCard: CleanupTCCMap.enabledKey)",
            "LaunchSmokeTestSettingsCard: LaunchSmokeTestConfiguration.enabledKey)",
            "ResourceGateSettingsCard: DownloadGate.Configuration.largeDownloadThresholdMBKey)",
            "ResourceGateSettingsCard: DownloadGate.Configuration.lowBatteryThresholdPercentKey)",
            "ResourceGateSettingsCard: DownloadGate.Configuration.unpackedSizeMultiplierKey)",
            "ResourceGateSettingsCard: DownloadGate.Configuration.safetyMarginGBKey)",
            "ReadinessCard: ReadinessPresentation.dismissedKey) private var dismissed = false",
        ])
    }
}
