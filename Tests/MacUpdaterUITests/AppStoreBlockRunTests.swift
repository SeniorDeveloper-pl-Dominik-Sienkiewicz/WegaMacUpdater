import Foundation
import Testing

@testable import MacUpdaterCore
@testable import WegaMacUpdater

/// Owner decision 2026-12-28: when macOS does not let `mas` install App Store updates, the run
/// starts none of them, says why and leads to the App Store, instead of waiting out `mas`.
@Suite("Update run — App Store updates macOS blocks") @MainActor
struct AppStoreBlockRunTests {
    private struct Unexpected: Error { let arguments: [String] }

    private static let appID = "6502835663"
    private static let key = UpdatePlanner.key(name: appID, kind: .appStore)

    @Test func aBlockedUpdateIsNotStartedAndLeadsToTheAppStore() async throws {
        let (harness, runner) = Self.harness(system: Self.blocking)

        await harness.store.runUpdate(targetKeys: [Self.key])

        #expect(harness.reports.openedStorePages.map(\.absoluteString) == [Self.page])
        #expect(!runner.requests.contains { $0.arguments.first == "outdated" })
        #expect(!runner.requests.contains { $0.arguments.first == "upgrade" }, "mas would only hang")
        let report = try #require(harness.store.runReport)
        let entry = try #require(report.entries.first)
        #expect(entry.result == .notStarted)
        #expect(entry.appStorePage?.absoluteString == "macappstore://apps.apple.com/app/id6502835663")
        withLanguage(.pl) {
            #expect(entry.note(undo: nil)
                    == "pominęłam: ten macOS nie pozwala narzędziu mas instalować z App Store — zaktualizuj aplikację w App Store")
        }
        withLanguage(.en) {
            #expect(entry.note(undo: nil)
                    == "skipped: this macOS doesn't let mas install from the App Store — update the app in the App Store")
        }
        #expect(report.failureLogLinesBeyondTheSummary
                == ["Example App: pominięto — macOS nie pozwala mas instalować z App Store"])
        let row = UpdateRunResultRow.make(entry: entry, in: report, scan: harness.store, requestUndo: { _ in })
        #expect(row.onOpenAppStore != nil)
    }

    @Test func anUpdateMacOSAllowsStillRunsThroughMas() async throws {
        let (harness, runner) = Self.harness(system: Self.allowing)

        await harness.store.runUpdate(targetKeys: [Self.key])

        #expect(harness.reports.openedStorePages.isEmpty)
        #expect(runner.requests.contains { $0.arguments == ["upgrade", Self.appID] })
        let report = try #require(harness.store.runReport)
        let entry = try #require(report.entries.first)
        #expect(entry.result == .updated)
        #expect(entry.appStorePage == nil)
        let row = UpdateRunResultRow.make(entry: entry, in: report, scan: harness.store, requestUndo: { _ in })
        #expect(row.onOpenAppStore == nil)
    }

    private static let page = "macappstore://apps.apple.com/app/id6502835663"

    @Test(arguments: ["com.apple.Safari.extension", "com.apple.Safari.web-extension", "com.apple.Safari.content-blocker"])
    func approvedSafariUpdateOpensTheProductWithoutStartingAnInstallOrRescan(point: String) async throws {
        let (harness, runner) = Self.harness(system: Self.allowing)
        let check = try Self.installation(point: point, key: Self.key)
        defer { try? FileManager.default.removeItem(at: check.path) }
        let store = harness.store
        store.installationChecks = [check]
        store.status = .results
        store.selected = [Self.key]
        let review = try #require(store.makeReview(for: .all))
        try #require(store.reserveReview(review, filter: .all))
        #expect(harness.reports.openedStorePages.isEmpty)

        await store.runUpdate(approvedPlan: review)

        #expect(harness.reports.openedStorePages.map(\.absoluteString) == [Self.page])
        #expect(runner.requests.map(\.arguments).isEmpty)
        #expect(!store.updating && store.upgradeProgress == nil)
        #expect(store.masOutdated.count == 1)
        let entry = try #require(store.runReport?.entries.first)
        #expect(entry.result == .notStarted)
        #expect(entry.appStorePage?.absoluteString == Self.page)
        #expect(entry.note(undo: nil).contains("Safari"))
    }

    @Test func onlyTheOrdinaryAppInAMixedBatchGoesToMas() async throws {
        let (harness, runner) = Self.harness(system: Self.allowing)
        let extra = MasOutdatedApp(appStoreID: "123", name: "Example App", installedVersion: "1", currentVersion: "2")
        let safari = try Self.installation(point: "com.apple.Safari.web-extension", key: "a:123")
        defer { try? FileManager.default.removeItem(at: safari.path) }
        let other = try Self.installation(point: "com.apple.share-services", key: Self.key)
        defer { try? FileManager.default.removeItem(at: other.path) }
        var activities: [UpdateActivity] = []
        harness.store.bind(ScanSinks(activity: { activities.append($0) }))
        harness.store.installationChecks = [safari, other]
        harness.store.masOutdated.append(extra)

        await harness.store.runUpdate(targetKeys: [Self.key, "a:123"])

        #expect(harness.reports.openedStorePages.map(\.absoluteString) == ["macappstore://apps.apple.com/app/id123"])
        #expect(runner.requests.filter { $0.arguments.first == "upgrade" }.map(\.arguments) == [["upgrade", Self.appID]])
        let report = try #require(harness.store.runReport)
        #expect(activities.last == .idle)
        #expect(report.statusTitle.contains("App Store"))
        #expect(report.updatedCount == 1)
        #expect(report.entries.first { $0.key == "a:123" }?.result == .notStarted)
        #expect(report.entries.first { $0.key == Self.key }?.result == .updated)
    }

    @Test func safariTitleWithoutSpotlightEvidenceStillOpensTheSelectedProduct() async throws {
        let (harness, runner) = Self.harness(system: Self.blocking)
        harness.store.masOutdated = [
            .init(appStoreID: Self.appID, name: "Example for Safari", installedVersion: "1", currentVersion: "2"),
            .init(appStoreID: "123", name: "Other for Safari", installedVersion: "1", currentVersion: "2")
        ]

        await harness.store.runUpdate(targetKeys: [Self.key])

        #expect(harness.reports.openedStorePages.map(\.absoluteString) == [Self.page])
        #expect(runner.requests.map(\.arguments).isEmpty)
        let report = try #require(harness.store.runReport)
        #expect(report.entries.map(\.key) == [Self.key])
        withLanguage(.pl) { #expect(report.statusTitle == "Dokończ aktualizację w App Store") }
        withLanguage(.en) { #expect(report.wegaLine == "Finish updating in the App Store") }
        #expect(report.updatedCount == 0)
    }

    @Test func severalBlockedProductsKeepIndividualLinksWithoutOpeningSeveralPages() async throws {
        let (harness, runner) = Self.harness(system: Self.blocking)
        harness.store.masOutdated.append(.init(appStoreID: "123", name: "Other", installedVersion: "1", currentVersion: "2"))

        await harness.store.runUpdate(targetKeys: [Self.key, "a:123"])

        #expect(runner.requests.map(\.arguments) == [["version"]])
        #expect(harness.reports.openedStorePages.count == 1)
        let report = try #require(harness.store.runReport)
        #expect(Set(report.entries.compactMap { $0.appStorePage?.absoluteString }) == [
            Self.page, "macappstore://apps.apple.com/app/id123"
        ])
        #expect(report.updatedCount == 0)
    }

    @Test func refusedStoreLaunchKeepsTheManualActionVisible() async throws {
        let (harness, runner) = Self.harness(system: Self.blocking)
        harness.reports.acceptStoreLaunch = false

        await harness.store.runUpdate(targetKeys: [Self.key])

        #expect(harness.store.showsRunSummary)
        let report = try #require(harness.store.runReport)
        let entry = try #require(report.entries.first)
        var pages: [URL] = []
        let row = UpdateRunResultRow.make(entry: entry, in: report, scan: harness.store, requestUndo: { _ in },
                                          openAppStore: { pages.append($0) })
        row.onOpenAppStore?()
        #expect(pages.map(\.absoluteString) == [Self.page])
        #expect(runner.requests.map(\.arguments) == [["version"]])
    }

    private static func installation(point: String, key: String) throws -> InstallationCheck {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".app")
        let contents = root.appendingPathComponent("Contents/PlugIns/Example.appex/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "NSExtension": ["NSExtensionPointIdentifier": point]
        ], format: .binary, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        let app = ApplicationInfo(path: root, name: "Example", bundleIdentifier: "org.example.app", version: "1",
                                  installDate: nil, updateDate: nil, isManagedByBrew: false, isManagedByMas: true)
        return InstallationCheck(app: app, sources: [
            .init(source: "App Store", outcome: .outdated, availableVersion: "2", policyKey: key)
        ], checkedAt: Date())
    }

    private static let blocking = OperatingSystemVersion(majorVersion: 27, minorVersion: 4, patchVersion: 0)
    private static let allowing = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)

    private static func harness(
        system: OperatingSystemVersion
    ) -> (ScanStoreRuntimeHarness, ScanStoreRuntimeProcessRunner) {
        let runner = ScanStoreRuntimeProcessRunner(
            run: { request in
                switch request.arguments {
                case ["version"]:
                    return ProcessResult(exitCode: 0, stdout: "7.0.0\n", stderr: "")
                case ["upgrade", appID], ["outdated"]:
                    return ProcessResult(exitCode: 0, stdout: "", stderr: "")
                case ["outdated", "--json=v2", "--greedy", "--greedy-latest", "--greedy-auto-updates"]:
                    return ProcessResult(exitCode: 0, stdout: #"{"formulae":[],"casks":[]}"#, stderr: "")
                case ["outdated", "-g", "--json"]:
                    return ProcessResult(exitCode: 0, stdout: "{}", stderr: "")
                default:
                    throw Unexpected(arguments: request.arguments)
                }
            },
            events: { .failure(Unexpected(arguments: $0.arguments)) }
        )
        let harness = makeScanStoreRuntimeHarness(runner: runner, systemVersion: system)
        harness.store.masOutdated = [MasOutdatedApp(appStoreID: appID, name: "Example App",
                                                    installedVersion: "1", currentVersion: "2")]
        return (harness, runner)
    }
}
