import Combine
import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore
@testable import WegaMacUpdater

/// What lies between the parts of „Narzędzia AI”: the real reader over a profile on disk, the store
/// and the texts of the screens, with doubles only where this Mac begins.
@Suite("AI Tools from the profile to the screens") @MainActor
struct AIToolsGapTests {
    @Test func aProfileOnDiskReachesTheBandTheListAndTheMenuBarAfterALaunchWithoutAWindow() async throws {
        let profile = try ClaudeProfileFixture.standard("gap-launch")
        defer { profile.tearDown() }
        let wega = Wega(profile)
        defer { wega.tearDown() }

        wega.store.start(following: [])
        await wega.store.runningCheck?.value

        let facts = AIToolsWindowFacts(wega.store)
        #expect(facts == AIToolsWindowFacts(isVisible: true, newerPlugins: 1, hasList: true))
        #expect(facts.sidebarCount == 1)
        let result = try #require(wega.store.result)
        let rows = AIToolsPluginListText.plugins(result.plugins, in: .all)
        #expect(rows.map(\.displayName) == ["formatter", "notes", "reviewer"])
        #expect(rows.first.flatMap(AIToolsPluginListText.version) == AIToolsRowVersion(installed: "1.9.0", newer: "1.10.0"))
        withLanguage(.pl) {
            #expect(wega.band?.summary == "3 pluginy · 1 z nowszą wersją · 1 wymaga uwagi")
            let icon = MenuBarStatusPresentation(
                count: 0, isChecking: false, failed: false, incomplete: false,
                lastCheck: AIToolsSamples.checkedAt, newerPlugins: facts.newerPlugins)
            #expect(icon.statusText == "Aplikacje są aktualne")
        }
    }

    @Test func aRestartShowsTheSavedListWithoutANumberUntilTheProfileIsReadAgain() async throws {
        let profile = try ClaudeProfileFixture.standard("gap-restart")
        defer { profile.tearDown() }
        let earlier = Wega(profile)
        defer { earlier.tearDown() }
        earlier.store.start(following: [])
        await earlier.store.runningCheck?.value
        let saved = try #require(earlier.store.result)

        let restarted = Wega(profile)
        defer { restarted.tearDown() }
        restarted.store.start(following: [])

        // Nothing has been waited for yet, so the check started just now cannot have ended.
        #expect(restarted.store.result == saved)
        #expect(restarted.store.age == .restored)
        #expect(AIToolsWindowFacts(restarted.store) == AIToolsWindowFacts(isVisible: true, newerPlugins: 0, hasList: true))
        withLanguage(.pl) {
            let summary = restarted.band?.summary ?? ""
            #expect(summary.hasPrefix("Poprzedni wynik z "), "\(summary)")
        }

        await restarted.store.runningCheck?.value
        #expect(restarted.store.age == .current)
        #expect(AIToolsWindowFacts(restarted.store).newerPlugins == 1)

        restarted.store.setSwitch(false)
        #expect(restarted.results.load() == nil, "nothing is left in the file")
    }

    @Test func aConfirmedRefreshBringsTheCatalogsNewVersionIntoTheListAndTheNumber() async throws {
        let profile = try ClaudeProfileFixture.standard("gap-new-version")
        defer { profile.tearDown() }
        let catalog = ".claude/plugins/marketplaces/sample-tools"
        let manifest = "\(catalog)/plugins/formatter/.claude-plugin/plugin.json"
        try profile.write(#"{ "name": "formatter", "version": "1.9.0" }"#, to: manifest)
        let list = ".claude/plugins/known_marketplaces.json"
        let listText = try PackageSourceLocator.read("Tests/MacUpdaterTests/Fixtures/claude-known-marketplaces.json")
            .replacingOccurrences(of: "__PROFILE__", with: profile.home.appendingPathComponent(".claude").path)
            .replacingOccurrences(of: "2026-12-11T00:00:00.000Z", with: "2026-12-29T10:00:00.000Z")
        // What Claude Code does on an update: a new copy of the catalog, then its date in the list.
        let claude = ScanStoreRuntimeProcessRunner { _ in
            try profile.write(#"{ "name": "formatter", "version": "2.0.0" }"#, to: manifest)
            try profile.write(listText, to: list)
            return ProcessResult(exitCode: 0, stdout: #"{ "outcome": "ok" }"#, stderr: "")
        }
        let reader = ClaudePluginReader(home: profile.home) { _ in }
        let wega = Wega(profile, refresher: ClaudeCatalogRefresh(
            runner: claude,
            home: profile.home,
            locateCommand: { URL(filePath: "/test/bin/claude") },
            knownCatalogs: { await reader.knownCatalogs() },
            environment: [:]
        ))
        defer { wega.tearDown() }
        wega.store.start(following: [])
        await wega.store.runningCheck?.value
        try #require(wega.store.newerCount == 0)

        wega.store.refreshCatalog("sample-tools")
        let whileRunning = wega.store.refreshes
        await wega.store.refreshTask?.value
        await wega.store.runningCheck?.value

        #expect(claude.requests.count == 1)
        #expect(wega.store.refreshes == ["sample-tools": .ended(.done)])
        #expect(wega.store.newerCount == 1)
        let result = try #require(wega.store.result)
        let first = AIToolsPluginListText.plugins(result.plugins, in: .available).first
        #expect(first.flatMap(AIToolsPluginListText.version) == AIToolsRowVersion(installed: "1.9.0", newer: "2.0.0"))
        let refreshed = try #require(result.catalogs.first { $0.name == "sample-tools" })
        withLanguage(.pl) {
            let now = AIToolsSamples.checkedAt
            let control = AIToolsCatalogText.control(for: refreshed, in: wega.store.refreshContext, now: now)
            #expect(control.text.hasPrefix("Katalog z dziś, "), "\(control.text)")
            #expect(AIToolsSectionText.announcement(
                from: whileRunning, in: wega.store.refreshContext, catalogs: result.catalogs, now: now) == control.text)
        }
    }

    @Test func aRefreshWhoseFollowingCheckFailsStillShowsHowItEnded() async {
        let wega = AIToolsStoreFixture()
        defer { wega.tearDown() }
        await wega.check(.result(AIToolsSamples.result()))
        wega.store.refreshCatalog("sample-tools")
        wega.refresher.finish(1, with: .ended(.done))
        await wega.store.refreshTask?.value

        wega.reader.finish(wega.reader.started, with: .failed(.damagedData))
        await wega.checksEnded()

        #expect(wega.store.refreshes == ["sample-tools": .ended(.done)], "the row would turn for ever")
        #expect(wega.store.age == .afterFailure(.damagedData))
    }

    /// The call touches the store of the running app, which no test may run, so its place in the
    /// launch is read from the source.
    @Test func thePluginChecksStartWithTheAppAfterTheSecondCopyHasLeft() throws {
        let app = try PackageSourceLocator.read("Sources/MacUpdater/MacUpdaterApp.swift")
        let launch = try body(of: "func applicationDidFinishLaunching", in: app)
        let guardLine = try #require(launch.range(of: "guard enforceSingleInstance() else { return }"))
        let call = try #require(launch.range(of: "startPluginChecks()"))
        #expect(guardLine.upperBound <= call.lowerBound)

        let start = try body(of: "private func startPluginChecks()", in: app)
        let liveStore = "AIToolsStore" + ".shared"
        #expect(start.contains("let agent = MenuBarAgent.shared"))
        #expect(start.contains("\(liveStore).start(following:"))
        #expect(start.contains("agent.$isChecking.eraseToAnyPublisher()"))
        #expect(start.contains("agent.$windowScanRunning.eraseToAnyPublisher()"))
    }

    @Test func aCheckInTheBackgroundAndOneInTheWindowEachStartAPluginCheck() async {
        let wega = AIToolsStoreFixture()
        defer { wega.tearDown() }
        let (defaults, tearDown) = TestDefaults.isolated("ai-tools-background-check")
        defer { tearDown() }
        let agent = MenuBarAgent(defaults: defaults) { _ in
            MenuBarScanResult(brew: nil, mas: [], npm: [], manualApps: [], failedChecks: 0,
                              scannedAt: AIToolsSamples.checkedAt, total: 0)
        }
        wega.store.start(following: [
            agent.$isChecking.eraseToAnyPublisher(),
            agent.$windowScanRunning.eraseToAnyPublisher(),
        ])
        let atLaunch = wega.reader.started

        await agent.checkNow()
        #expect(wega.reader.started == atLaunch + 1, "beside the check in the background")

        agent.setWindowScanRunning(true)
        agent.setWindowScanRunning(false)
        #expect(wega.reader.started == atLaunch + 2, "beside the check in the window")

        for number in stride(from: 1, through: wega.reader.started, by: 1) {
            wega.reader.finish(number, with: .notFound)
        }
        await wega.checksEnded()
    }

    // MARK: - Helpers

    /// The source from `declaration` to the closing brace of that method.
    private func body(of declaration: String, in source: String) throws -> Substring {
        let start = try #require(source.range(of: declaration))
        let rest = source[start.lowerBound...]
        let end = try #require(rest.range(of: "\n    }\n"))
        return rest[..<end.upperBound]
    }
}

/// The plugin store of one run of Wega over a profile folder: the real reader and the real saved
/// file, which a second run finds again.
@MainActor
private struct Wega {
    let results: AIToolsSavedResult
    let store: AIToolsStore
    let tearDown: () -> Void

    init(_ profile: ClaudeProfileFixture, refresher: any AIToolsRefreshing = FakeAIToolsRefresher()) {
        let (defaults, tearDown) = TestDefaults.isolated("ai-tools-gap")
        self.tearDown = tearDown
        let scanFile = profile.home.appendingPathComponent("support/last-scan.json")
        results = AIToolsSavedResult(io: FileScanSnapshotIO(fileURL: AIToolsSavedResult.fileURL(beside: scanFile)))
        store = AIToolsStore(
            reader: ClaudePluginReader(home: profile.home) { _ in },
            refresher: refresher,
            results: results,
            prober: FakeAIToolsProber(.commandAndList),
            defaults: defaults,
            now: { AIToolsSamples.checkedAt }
        )
    }

    var band: AIToolsBand? {
        AIToolsSectionText.band(store.section, result: store.result, age: store.age,
                                isChecking: store.isChecking, now: AIToolsSamples.checkedAt)
    }
}
