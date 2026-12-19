import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@MainActor
struct ScanAcceptanceTests {
    @Test func practiceEndsInOneScanWithoutRealSelectionsOrConsent() async {
        let (defaults, teardown) = TestDefaults.isolated("first-scan")
        defer { teardown() }
        let guide = GuideSession(defaults: defaults, hasSnapshot: false, background: false)
        let demo = WegaGuideDemo()
        let runner = InventoryStalenessTests.idleBrewRunner()
        let scan = makeScanStoreRuntimeHarness(runner: runner).store
        demo.next()
        demo.next()
        demo.selected = true
        demo.next()
        demo.back()
        #expect(demo.queueCount == 1)
        demo.next()
        demo.next()
        #expect(demo.step == .start)
        for _ in 0..<2 where guide.acceptScan(canScan: GuideScanState(scan: scan, agentBusy: false).canScan) {
            scan.startCheck()
        }
        await scan.scanTask?.value
        #expect(runner.requests.filter { $0.arguments.contains("--json=v2") }.count == 1)
        #expect(scan.selected.isEmpty)
        #expect(BackgroundUpdateOptInStore(defaults: defaults).tokens.isEmpty)
    }

    @Test func changingSchedulePreservesReleaseScopeWithoutGrantingConsent() {
        let (defaults, teardown) = TestDefaults.isolated("release-scope")
        defer { teardown() }
        let agent = MenuBarAgent(defaults: defaults)
        let key = "c:editor"
        UpdatePolicyStore(defaults: defaults).skip(key: key, name: "Editor", version: "2")
        agent.interval = .daily
        let rules = UpdatePolicyStore(defaults: defaults).policiesMap
        #expect(UpdatePlanner.isSuppressed(key: key, availableVersion: "2", policies: rules))
        #expect(!UpdatePlanner.isSuppressed(key: key, availableVersion: "3", policies: rules))
        #expect(MenuBarAgent(defaults: defaults).interval == .daily)
        #expect(BackgroundUpdateOptInStore(defaults: defaults).tokens.isEmpty)
        #expect(!agent.isPolling)
    }

    @Test func incompleteResultsNameOnlyFailedSources() {
        let failed = ScanSourceReport(outcome: .failed("offline"))
        var reports = ScanSourceReports(brew: .init(outcome: .succeeded), mas: .init(outcome: .notInstalled))
        #expect(SourceCommunication.failureNote(reports) == nil)
        reports.npm = failed
        withLanguage(.en) {
            #expect(SourceCommunication.failureNote(reports) == "Could not check: npm")
        }
        reports.brewMetadata = failed
        withLanguage(.pl) {
            #expect(SourceCommunication.failureNote(reports) == "Nie udało się sprawdzić: npm, Katalog Homebrew")
        }
    }

    @Test func changingLanguageDuringRefreshKeepsQueueAndOneWindowScan() async throws {
        try await LocalizedStrings.withScopedLanguage(.pl) {
            let (defaults, teardown) = TestDefaults.isolated("scan-language")
            defer { teardown() }
            defaults.set("updates.cli", forKey: SidebarSelection.storageKey)
            let locale = LocalizationManager(defaults: defaults)
            locale.language = .pl
            let agent = MenuBarAgent(defaults: defaults)
            var activity: [Bool] = []
            weak var activeStore: ScanStore?
            let runner = ScanStoreRuntimeProcessRunner { request in
                let output = request.arguments.contains("--json=v2")
                    ? #"{"formulae":[{"name":"tool","installed_versions":["1"],"current_version":"2"}],"casks":[]}"#
                    : request.arguments.contains("--json") ? "{}" : ""
                return ProcessResult(exitCode: 0, stdout: output, stderr: "")
            }
            let harness = makeScanStoreRuntimeHarness(runner: runner, onWindowScanRunning: { running in
                agent.setWindowScanRunning(running)
                activity.append(running)
                if running {
                    locale.language = .en
                    #expect(agent.checkInProgress)
                    #expect(activeStore?.selected == ["f:tool"])
                    activeStore?.startCheck()
                }
            })
            let scan = harness.store
            activeStore = scan
            scan.brewOutdated = .init(formulae: [.init(name: "tool", installedVersions: ["1"], currentVersion: "2")], casks: [])
            scan.status = .results
            scan.selected = ["f:tool"]
            scan.startCheck()
            let task = try #require(scan.scanTask)
            await task.value
            #expect(activity == [true, false])
            #expect(!agent.checkInProgress)
            #expect(runner.requests.filter { $0.arguments.contains("--json=v2") }.count == 1)
            #expect(locale.language == .en)
            #expect(defaults.string(forKey: SidebarSelection.storageKey) == "updates.cli")
            #expect(scan.selected == ["f:tool"])
            #expect(scan.updateTargets(for: .all).map(\.key) == ["f:tool"])
        }
    }
}
