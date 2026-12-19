import Foundation
import Testing
@testable import MacUpdaterCore

/// `brew install` refuses a disabled cask, so a scan must not offer one for an app that
/// Homebrew does not manage yet.
@Suite("Disabled casks in the application scan")
struct DisabledCaskScanTests {
    private func casks(_ json: String) throws -> [BrewCask] {
        try JSONDecoder().decode([BrewCask].self, from: Data(json.utf8))
    }

    private func scan(
        appNamed name: String,
        installedCasks: Set<String> = [],
        availableCasks: [BrewCask],
        customMappings: [String: String] = [:]
    ) throws -> ApplicationInfo {
        let directory = FileManager.default.temporaryDirectory
            .appending(component: "DisabledCaskScanTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let contents = directory.appending(path: "\(name).app/Contents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleName": name, "CFBundleShortVersionString": "1.6.3"],
            format: .xml,
            options: 0
        )
        try plist.write(to: contents.appending(component: "Info.plist"))

        let applications = try ApplicationScanner(matcher: CaskMatcher(customMappings: customMappings))
            .scanApplications(in: directory, installedCasks: installedCasks, availableCasks: availableCasks)
        return try #require(applications.first)
    }

    @Test func disabledCaskIsNotOfferedForAnUnmanagedApp() throws {
        let available = try casks(#"[{"token": "eloquent", "name": ["Eloquent"], "disabled": true}]"#)

        let app = try scan(appNamed: "Eloquent", availableCasks: available)

        #expect(app.caskToken == nil)
        #expect(app.caskMatchProvenance == nil)
    }

    @Test func activeCaskIsStillOffered() throws {
        let available = try casks(#"[{"token": "eloquent", "name": ["Eloquent"], "disabled": false}]"#)

        #expect(try scan(appNamed: "Eloquent", availableCasks: available).caskToken == "eloquent")
    }

    @Test func curatedMappingDoesNotRescueADisabledCask() throws {
        let available = try casks(#"[{"token": "old-tool", "name": ["Old Tool"], "disabled": true}]"#)

        let app = try scan(appNamed: "Renamed", availableCasks: available, customMappings: ["Renamed": "old-tool"])

        #expect(app.caskToken == nil)
    }

    @Test func activeCaskWinsOverADisabledOneWithTheSameName() throws {
        let available = try casks(#"""
        [{"token": "tool-old", "name": ["Tool"], "disabled": true},
         {"token": "tool-new", "name": ["Tool"], "disabled": false}]
        """#)

        #expect(try scan(appNamed: "Tool", availableCasks: available).caskToken == "tool-new")
    }

    @Test func installedDisabledCaskStaysManaged() throws {
        let available = try casks(#"[{"token": "eloquent-app", "name": ["Eloquent"], "disabled": true}]"#)

        let app = try scan(appNamed: "Eloquent", installedCasks: ["eloquent-app"], availableCasks: available)

        #expect(app.isManagedByBrew)
        #expect(app.caskToken == "eloquent-app")
    }

    @Test func disabledStateSurvivesTheCatalogCache() throws {
        let available = try casks(#"[{"token": "eloquent", "name": ["Eloquent"], "disabled": true}]"#)
        let cached = try JSONDecoder().decode([BrewCask].self, from: JSONEncoder().encode(available))

        #expect(try scan(appNamed: "Eloquent", availableCasks: cached).caskToken == nil)
    }
}
