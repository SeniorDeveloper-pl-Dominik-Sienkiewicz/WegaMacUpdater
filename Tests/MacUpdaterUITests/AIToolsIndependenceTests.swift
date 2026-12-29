import Combine
import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// The app's scan store and the plugin store side by side, each real, with doubles at their edges.
/// They are connected as in the app: the plugin store only hears that an app check is running.
@Suite("Independence of the app check from the plugin check") @MainActor
struct AIToolsIndependenceTests {
    @Test func anAppCheckEndsTheSameWhenTheProfileGivesNoPlugins() async throws {
        let alone = try await appCheck()
        #expect(alone.failedSources == 0)
        #expect(alone.isComplete)

        let list = ".claude/plugins/installed_plugins.json"
        let cases = [
            Cause(name: "no permission", section: .noPermission, profile: try .standard("independence-unreadable")),
            Cause(name: "damaged data", section: .damaged, profile: try .standard("independence-damaged")),
            Cause(name: "zero plugins", section: .zeroPlugins, profile: try .init("independence-empty")),
            Cause(name: "no Claude Code", section: .notFound, probe: .nothing, profile: try .init("independence-missing")),
        ]
        defer { cases.forEach { $0.profile.tearDown() } }
        try cases[0].profile.setPermissions(0o000, at: list)
        try cases[1].profile.write("{", to: list)

        for cause in cases {
            let plugins = PluginSide(cause.profile, probe: cause.probe)
            defer { plugins.tearDown() }
            await plugins.connect()

            let beside = try await appCheck(beside: plugins)

            #expect(plugins.store.section == cause.section, "\(cause.name)")
            #expect(beside == alone, "\(cause.name)")
        }
    }

    @Test func anAppCheckNeitherWaitsForARefreshNorFailsWithIt() async throws {
        let alone = try await appCheck()
        let profile = try ClaudeProfileFixture.standard("independence-refresh")
        defer { profile.tearDown() }
        let plugins = PluginSide(profile)
        defer { plugins.tearDown() }
        await plugins.connect()

        let failures: [(cause: String, outcome: AIToolsRefreshOutcome)] = [
            ("source unreachable", .unreachable),
            ("timeout", .tooLong),
        ]
        for (number, failure) in zip(1..., failures) {
            plugins.store.refreshCatalog("sample-tools")
            let refresh = try #require(plugins.store.refreshTask, "\(failure.cause)")

            let during = try await appCheck(beside: plugins)
            #expect(plugins.store.refreshes["sample-tools"] == .running, "\(failure.cause)")
            #expect(during == alone, "while the command runs, \(failure.cause)")

            plugins.refresher.finish(number, with: .ended(failure.outcome))
            await refresh.value
            await plugins.store.runningCheck?.value
            try #require(plugins.store.refreshes["sample-tools"] == .ended(failure.outcome), "\(failure.cause)")

            let after = try await appCheck(beside: plugins)
            #expect(after == alone, "after the command has failed, \(failure.cause)")
        }
    }

    @Test func itemsKeysAndTheSharedCountAreTheSameWithAndWithoutPlugins() async throws {
        let alone = try await appCheck()
        let profile = try ClaudeProfileFixture.standard("independence-items")
        defer { profile.tearDown() }
        let plugins = PluginSide(profile)
        defer { plugins.tearDown() }
        await plugins.connect()

        let beside = try await appCheck(beside: plugins)

        let found = try #require(plugins.store.result).plugins.map(\.displayName)
        try #require(plugins.store.newerCount > 0, "a plugin that could be counted")
        #expect(beside.items == alone.items)
        #expect(beside.keys == alone.keys)
        #expect(beside.count == alone.count)
        #expect(beside.reportedCounts == alone.reportedCounts)
        #expect(beside.keys == [
            "f:independence-formula", "c:independence-cask", "a:123", "n:independence-package",
        ])
        #expect(beside.count == UnifiedUpdateCount(installable: 4, manual: 1))
        for name in found {
            #expect(!beside.keys.contains { $0.hasSuffix(":\(name)") }, "\(name)")
        }
    }

    @Test func aPluginCheckThatNeverEndsDoesNotHoldUpTheAppCheck() async throws {
        let reader = FakeAIToolsReader()
        let profile = try ClaudeProfileFixture("independence-endless")
        defer { profile.tearDown() }
        let plugins = PluginSide(profile, reader: reader, now: { reader.now() })
        defer { plugins.tearDown() }
        plugins.store.start(following: [plugins.appIsChecking.eraseToAnyPublisher()])
        defer {
            for number in stride(from: 1, through: reader.started, by: 1) { reader.finish(number, with: .notFound) }
        }

        var finished: AppCheck?
        let run = Task { finished = try await appCheck(beside: plugins) }
        await giveWay { finished != nil }

        #expect(finished?.isComplete == true, "the app check waits for the plugin check")
        try #require(reader.started == 2, "the app check started a plugin check of its own")
        #expect(plugins.store.isChecking)
        #expect(reader.cancelled.isEmpty)
        if finished != nil { try await run.value }
    }

    @Test func checkingPluginsAgainStartsNoAppCheck() async throws {
        let profile = try ClaudeProfileFixture.standard("independence-check-again")
        defer { profile.tearDown() }
        let plugins = PluginSide(profile)
        defer { plugins.tearDown() }
        var appChecks = 0
        let watch = plugins.appIsChecking.filter { $0 }.sink { _ in appChecks += 1 }
        defer { watch.cancel() }
        let app = makeApp(reportingTo: plugins)
        await plugins.connect()

        plugins.store.checkAgain()
        let check = try #require(plugins.store.runningCheck)
        await check.value

        #expect(plugins.store.hasList)
        #expect(app.harness.store.scanTask == nil)
        #expect(app.harness.store.status == .ready)
        #expect(app.runner.requests.isEmpty)
        #expect(appChecks == 0)
    }

    @Test func anAppScanSavedEarlierOpensAfterAPluginCheckWasSaved() async throws {
        let earlier = makeApp()
        await earlier.harness.store.runCheck()
        let saved = try #require(earlier.harness.snapshots.data)

        let profile = try ClaudeProfileFixture.standard("independence-saved")
        defer { profile.tearDown() }
        let scanFile = profile.home.appendingPathComponent("WegaMacUpdater/last-scan.json")
        try FileScanSnapshotIO(fileURL: scanFile).write(saved)
        let pluginFile = FileScanSnapshotIO(fileURL: AIToolsSavedResult.fileURL(beside: scanFile))
        let plugins = PluginSide(profile, results: AIToolsSavedResult(io: pluginFile))
        defer { plugins.tearDown() }
        await plugins.connect()
        try #require(AIToolsSavedResult(io: pluginFile).load()?.plugins.isEmpty == false)

        let restarted = makeApp()
        try restarted.harness.snapshots.write(try #require(try FileScanSnapshotIO(fileURL: scanFile).read()))
        restarted.harness.store.restoreLastScan()

        #expect(restarted.harness.store.status == .results)
        #expect(restarted.harness.store.allItems == earlier.harness.store.allItems)
        #expect(restarted.harness.store.updateCount == earlier.harness.store.updateCount)
    }

    // MARK: - The app check

    /// A profile that gives no plugins, and what the section says about it.
    private struct Cause {
        let name: String
        let section: AIToolsStore.Section
        var probe = AIToolsProbe.commandAndList
        let profile: ClaudeProfileFixture
    }

    /// Everything an app check ends with.
    private struct AppCheck: Equatable {
        let items: [OutdatedItem]
        let manual: [ManualOutdatedApp]
        let count: UnifiedUpdateCount
        let failedSources: Int
        let unavailableSources: Int
        let isComplete: Bool
        let sources: ScanSourceReports
        let reports: [ScanStoreRuntimeReportRecorder.Report]
        let saved: ScanSnapshot

        var keys: [String] { items.map(\.key) }
        var reportedCounts: [Int] { reports.map(\.count) }
    }

    private struct App {
        let harness: ScanStoreRuntimeHarness
        let runner: ScanStoreRuntimeProcessRunner
    }

    /// Later than any result another suite may have left in the shared menu bar agent.
    private static let scanTime = Date(timeIntervalSince1970: 4_102_444_800)

    /// The app's scan store over one update of each kind and one the user installs by hand.
    private func makeApp(reportingTo plugins: PluginSide? = nil) -> App {
        let runner = ScanStoreRuntimeProcessRunner { request in
            let stdout = switch request.arguments {
            case ["outdated", "--json=v2", "--greedy", "--greedy-latest", "--greedy-auto-updates"]:
                #"""
                {"formulae":[{"name":"independence-formula","installed_versions":["1.0"],"current_version":"2.0"}],
                 "casks":[{"name":"independence-cask","installed_versions":["1.0"],"current_version":"2.0"}]}
                """#
            case ["outdated"]:
                "123 Independence App (1.0 -> 2.0)"
            case ["outdated", "-g", "--json"]:
                #"{"independence-package":{"current":"1.0","wanted":"2.0","latest":"2.0"}}"#
            default:
                ""
            }
            return ProcessResult(exitCode: 0, stdout: stdout, stderr: "")
        }
        let manual = ManualOutdatedApp(
            name: "Independence Manual",
            path: URL(fileURLWithPath: "/Applications/Independence Manual.app"),
            installedVersion: "1.0",
            availableVersion: "2.0",
            source: .sparkle
        )
        let appIsChecking = plugins?.appIsChecking
        let harness = makeScanStoreRuntimeHarness(
            runner: runner,
            manualScan: { _, _ in ([manual], 0) },
            now: { Self.scanTime },
            onWindowScanRunning: { appIsChecking?.send($0) }
        )
        return App(harness: harness, runner: runner)
    }

    /// One app check in a new scan store. With `plugins`, their store hears it start, and the
    /// plugin check it starts beside it has ended on return unless its reader is held.
    private func appCheck(beside plugins: PluginSide? = nil) async throws -> AppCheck {
        let app = makeApp(reportingTo: plugins)
        let store = app.harness.store
        await store.runCheck()
        let result = AppCheck(
            items: store.allItems,
            manual: store.visibleManual,
            count: store.updateCount,
            failedSources: store.failedSources,
            unavailableSources: store.unavailableSources,
            isComplete: store.lastScanComplete,
            sources: store.sourceReports,
            reports: app.harness.reports.reports,
            saved: try JSONDecoder().decode(ScanSnapshot.self, from: try #require(app.harness.snapshots.data))
        )
        if plugins?.holdsChecks == false { await plugins?.store.runningCheck?.value }
        return result
    }

    /// Lets other work go on until `done`, without a clock. It gives up after many more turns than
    /// an app check over fakes needs, so that a held one fails instead of hanging.
    private func giveWay(until done: () -> Bool) async {
        for _ in 0..<200_000 where !done() {
            await Task.detached(priority: .background) { await Task.yield() }.value
        }
    }
}

/// The plugin store over a real profile folder, or over a reader the test holds.
@MainActor
private struct PluginSide {
    let appIsChecking = CurrentValueSubject<Bool, Never>(false)
    let refresher = FakeAIToolsRefresher()
    let store: AIToolsStore
    let holdsChecks: Bool
    let tearDown: () -> Void

    init(
        _ profile: ClaudeProfileFixture,
        probe: AIToolsProbe = .commandAndList,
        reader: (any AIToolsReading)? = nil,
        results: any AIToolsResultStoring = FakeAIToolsResults(),
        now: @escaping @Sendable () -> Date = { AIToolsSamples.checkedAt }
    ) {
        let (defaults, tearDown) = TestDefaults.isolated("ai-tools-independence")
        self.tearDown = tearDown
        holdsChecks = reader != nil
        store = AIToolsStore(
            reader: reader ?? ClaudePluginReader(home: profile.home),
            refresher: refresher,
            results: results,
            prober: FakeAIToolsProber(probe),
            defaults: defaults,
            now: now
        )
    }

    /// Connects the store to the app check, as at launch, and lets its first check end.
    func connect() async {
        store.start(following: [appIsChecking.eraseToAnyPublisher()])
        await store.runningCheck?.value
    }
}
