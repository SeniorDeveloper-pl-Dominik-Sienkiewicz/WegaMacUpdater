import Testing
import Foundation
import MacUpdaterCore
@testable import WegaMacUpdater

@MainActor
struct LibraryNavigationTests {
    private let app = ApplicationInfo(path: URL(fileURLWithPath: "/Demo/Example.app"), name: "Example",
                                      bundleIdentifier: "org.demo", version: "1", installDate: nil, updateDate: nil,
                                      isManagedByBrew: false, caskToken: nil)

    @Test func inspectionFollowsTheInstallationAndNeverTheDisplayName() {
        var other = app
        other.path = URL(fileURLWithPath: "/Other/Example.app")
        let scan = ScanStore()
        scan.manualOutdated = [other, app].map {
            ManualOutdatedApp(name: $0.name, path: $0.path, installedVersion: "1", availableVersion: "2", source: .obsidian)
        }
        let session = InventorySession()
        session.inspect(app)
        #expect(session.resolve(in: [other, app]) == app)
        #expect(session.resolve(in: [other]) == nil)
        #expect(InventoryDestination.key(for: app, scan: scan) == "m:" + app.path.path)
        #expect(InventoryDestination.rule(for: app, scan: scan)?.key == scan.manualOutdated.last?.policyKey)
        scan.manualOutdated.removeLast()
        #expect(InventoryDestination.key(for: app, scan: scan) == nil)
        session.inspect(other)
        #expect(session.resolve(in: [other, app]) == other)
        other.bundleIdentifier = "org.replacement"
        #expect(session.resolve(in: [other]) == nil)
    }

    @Test func returningToInventoryKeepsFilterAndAnchorUnlessThereIsANewQuery() {
        let session = InventorySession()
        session.search = "Example"
        session.anchor = app.id
        session.prepare(search: nil)
        #expect(session.search == "Example")
        #expect(session.anchor == app.id)
        session.prepare(search: "Another")
        #expect(session.search == "Another")
        #expect(session.anchor == nil)
    }

    @Test func anUnverifiedCaskMatchCannotOpenAnotherInstallation() {
        let scan = ScanStore()
        scan.brewOutdated = .init(formulae: [], casks: [.init(name: "demo", installedVersions: ["1"], currentVersion: "2")])
        var check = InstallationCheck(app: app, sources: [.init(source: "brew", outcome: .outdated)], checkedAt: .now)
        check.caskToken = "demo"
        scan.installationChecks = [check]
        scan.caskIconPaths["demo"] = URL(fileURLWithPath: "/Other/Example.app")
        #expect(InventoryDestination.key(for: app, scan: scan) == nil)
        #expect(InventoryDestination.rule(for: app, scan: scan) == nil)
        scan.caskIconPaths["demo"] = app.path
        #expect(InventoryDestination.key(for: app, scan: scan) == "c:demo")
    }

    @Test func settingsLinksSelectOnlyTheirOwnCard() {
        let route = SettingsRoute()
        route.show(.scanDirectories)
        #expect(route.consumeFocus(on: .advanced) == nil)
        #expect(route.consumeFocus(on: .checking) == .scanDirectories)
        route.show(.diagnostics)
        #expect(route.consumeFocus(on: .advanced) == .diagnostics)
    }

    @Test func diagnosticsOnlyNarrowForExactOperationEvidence() {
        let id = UUID()
        let match = LogEntry(date: .now, level: .error, category: .app, message: "Failed",
                             operationID: id, operationToken: "studio")
        let other = LogEntry(date: .now, level: .error, category: .app, message: id.uuidString)
        #expect(!match.fileText.contains(id.uuidString))
        let context = HistoryDiagnostics(operationID: id, token: "studio")
        #expect(HistoryDiagnostics(operationID: id, token: "other").matching([match]) == nil)
        #expect(context.matching([match, other]) == [match])
        #expect(context.matching([other]) == nil)
        #expect(HistoryDiagnostics(operationID: nil, token: "studio").matching([match]) == nil)
    }
}
