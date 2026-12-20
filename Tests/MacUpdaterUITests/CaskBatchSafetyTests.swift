import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Foreground cask safety hold") @MainActor
struct CaskBatchSafetyTests {
    @Test func safetyHoldIsNeitherAPasswordPromptNorAnAttemptedFailure() throws {
        let item = OutdatedItem(key: "cask:next", name: "next", from: "1", to: "2", kind: .cask)
        let runner = ScanStoreRuntimeProcessRunner { _ in throw BrewServiceError.brewNotFound }
        let harness = makeScanStoreRuntimeHarness(runner: runner)
        let store = harness.store
        #expect(!store.holdForSafety(item.key))
        store.caskBatchGate.observe(.rollbackFailed)
        #expect(store.holdForSafety(item.key))
        #expect(runner.requests.isEmpty)
        let report = UpdateRunReport.make(
            planned: [item],
            summary: UpdateRunSummary(items: [], diagnostics: [], needsSudoPassword: false),
            heldForSafetyKeys: store.heldForSafetyKeys, finishedAt: .now, stillOutdatedKeys: [item.key], confirmed: true)
        let row = try #require(report.entries.first)
        #expect(row.result == .notStarted)
        #expect(row.wasHeldForSafety)
        #expect(!row.pointsAtTouchIDCard)
        #expect(!row.wasSkipped)
        #expect(!report.wasStopped)
        #expect(report.failureLogLinesBeyondTheSummary.count == 1)
        store.beginRunBoard(planned: [item])
        #expect(!store.holdForSafety(item.key))
        #expect(store.heldForSafetyKeys.isEmpty)
    }

    @Test func oneMetadataProcessPerScanForCompleteCaskResponses() async {
        let token = "example-\(UUID().uuidString)"
        let runner = ScanStoreRuntimeProcessRunner { request in
            let json: String
            switch request.arguments {
            case ["outdated", "--json=v2", "--greedy", "--greedy-latest", "--greedy-auto-updates"]:
                json = #"{"formulae":[],"casks":[{"name":"\#(token)","installed_versions":["1"],"current_version":"2"}]}"#
            case ["info", "--cask", "--json=v2", token]:
                json = #"{"casks":[{"token":"\#(token)","url":"https://example.test/a","artifacts":[{"app":["Example.app"]}]}]}"#
            case ["outdated", "-g", "--json"]:
                json = "{}"
            default:
                json = ""
            }
            return ProcessResult(exitCode: 0, stdout: json, stderr: "")
        }
        let harness = makeScanStoreRuntimeHarness(runner: runner)
        for scan in 1...2 {
            await harness.store.runCheck(quiet: true)
            #expect(harness.store.caskDownloads[token] != nil)
            #expect(harness.store.caskProtection[token] == .protected)
            let calls = runner.requests.filter { $0.arguments == ["info", "--cask", "--json=v2", token] }
            #expect(calls.count == scan)
        }
    }
}
