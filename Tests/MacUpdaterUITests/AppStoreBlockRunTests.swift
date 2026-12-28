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

        #expect(runner.requests.contains { $0.arguments == ["upgrade", Self.appID] })
        let report = try #require(harness.store.runReport)
        let entry = try #require(report.entries.first)
        #expect(entry.result == .updated)
        #expect(entry.appStorePage == nil)
        let row = UpdateRunResultRow.make(entry: entry, in: report, scan: harness.store, requestUndo: { _ in })
        #expect(row.onOpenAppStore == nil)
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
