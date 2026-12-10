import Foundation
import MacUpdaterCore

/// The item that ended a batch early and the outcome it answered.
struct CleanupBatchStop: Equatable {
    let finding: CleanupFinding
    let outcome: CleanupRemovalOutcome
}

/// How a batch ended: how many items it took off the disk and, when it did not get through the
/// whole list, the item that stopped it.
struct CleanupBatchResult: Equatable {
    let removedCount: Int
    let stop: CleanupBatchStop?
}

extension CleanupStore {
    /// Removes the confirmed items one after another in their listed order, as one operation: only
    /// from idle, inside one `start(.removing(findingID: first))`. Each item goes through the
    /// single-item step, so the report must still back it and the remover re-validates it under a
    /// write lease. The batch stops at the first item that is not removed, and rescans once at the
    /// end if anything was removed.
    func removeBatch(_ intents: [CleanupRemovalIntent]) {
        guard phase == .idle, let first = intents.first else { return }
        publishBatchResult(nil)
        start(.removing(findingID: first.finding.id)) {
            let result = await self.runBatchStretch(intents[...], removedBefore: 0)
            self.publishBatchResult(result)
            if let stop = result.stop {
                WegaLog.warning(.app, Self.batchStopLogLine(for: stop, home: self.home))
            }
            if result.removedCount > 0 {
                await self.rescanAfterRemoval()
            }
        }
    }

    /// Runs `intents` in order inside an operation that already holds `.removing`, counting on from
    /// `removedBefore`, and returns at the first item that is not removed.
    private func runBatchStretch(
        _ intents: ArraySlice<CleanupRemovalIntent>, removedBefore: Int
    ) async -> CleanupBatchResult {
        var removed = removedBefore
        for intent in intents {
            let outcome = await removeItemOfRunningRemoval(intent)
            guard outcome == .removed else {
                return CleanupBatchResult(
                    removedCount: removed, stop: CleanupBatchStop(finding: intent.finding, outcome: outcome)
                )
            }
            removed += 1
        }
        return CleanupBatchResult(removedCount: removed, stop: nil)
    }

    /// The stopped item's path with `~` for the home and the kind of outcome. Never the processes
    /// that used it or the packages that need it: their arguments can carry tokens.
    static func batchStopLogLine(for stop: CleanupBatchStop, home: URL) -> String {
        let path = CleanupReportRenderer.tildePath(stop.finding.path.path, home: home)
        return "Porządki: zatrzymano na \(path) (\(outcomeKind(stop.outcome)))"
    }

    private static func outcomeKind(_ outcome: CleanupRemovalOutcome) -> String {
        switch outcome {
        case .removed: "removed"
        case .notRemovable: "not removable"
        case .needsInUseAcknowledgement: "in use"
        case .changedSinceScan: "changed since scan"
        case .nowRequiredBy: "now required"
        case .failed(let error): "failed: \(error)"
        }
    }
}
