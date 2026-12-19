import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Stop before pending operations") @MainActor
struct UpdateStopBoundaryTests {
    @Test func formulaBatchDoesNotStartAfterStop() async {
        let runner = ScanStoreRuntimeProcessRunner(run: { _ in
            ProcessResult(exitCode: 0, stdout: "", stderr: "")
        })
        let store = makeScanStoreRuntimeHarness(runner: runner).store
        let item = OutdatedItem(key: "f:unit-test", name: "unit-test", from: "1", to: "2", kind: .formula)
        store.updating = true
        store.cancelUpdate()

        let result = await store.runFormulaLane(items: [item], arguments: ["upgrade", "--", item.name])

        #expect(runner.requests.isEmpty)
        #expect(result.count == 1)
        #expect(result.first?.outcome == nil)
        #expect(store.updateInterruption.skippedKeys == [item.key])
    }

    @Test(arguments: [DownloadGate.Decision.allow, .postpone(reason: .lowBattery)])
    func stopDuringResourceCheckLeavesAllWorkUnattempted(decision: DownloadGate.Decision) async {
        let runner = ScanStoreRuntimeProcessRunner(run: { _ in
            ProcessResult(exitCode: 0, stdout: #"{"casks":[]}"#, stderr: "")
        })
        let stop = StopDuringPreparation()
        let store = makeScanStoreRuntimeHarness(runner: runner, resourceDecision: { _, _, _ in
            stop.store?.cancelUpdate()
            return decision
        }).store
        stop.store = store
        let token = "stop-\(UUID().uuidString)"
        defer {
            for operation in UpdateOperationStore.shared.operations() where operation.items.contains(where: { $0.token == token }) {
                UpdateOperationStore.shared.removeOperation(id: operation.id)
            }
        }
        store.brewOutdated = BrewOutdated(
            formulae: [BrewOutdatedItem(name: "tool-\(token)", installedVersions: ["1"], currentVersion: "2")],
            casks: [BrewOutdatedItem(name: token, installedVersions: ["1"], currentVersion: "2")]
        )
        store.caskProfiles[token] = CaskArtifactProfile(token: token, artifacts: [
            CaskArtifact(kind: .app, names: ["\(token).app"])
        ])
        let keys = Set(store.allItems.map(\.key))

        await store.runUpdate(targetKeys: keys)

        #expect(!runner.requests.contains { $0.arguments.first == "upgrade" })
        #expect(store.runReport?.status == .stopped)
        #expect(store.runReport?.entries.count == keys.count)
        #expect(store.runReport?.entries.allSatisfy { $0.result == .notStarted } == true)
        #expect(store.updateInterruption.skippedKeys == keys)
        #expect(!store.updating)
    }

    private final class StopDuringPreparation {
        weak var store: ScanStore?
    }
}
