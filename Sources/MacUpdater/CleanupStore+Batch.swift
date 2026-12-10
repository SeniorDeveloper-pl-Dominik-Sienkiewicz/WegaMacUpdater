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

/// A batch waiting at an item in use: the item and its processes, the items after it in their
/// order, how many items it already took off the disk, and whether a rescan is owed when it ends
/// (its own removals, or those of a batch it took over from).
struct CleanupPausedBatch: Equatable {
    let stop: CleanupBatchStop
    let remaining: [CleanupRemovalIntent]
    let removedCount: Int
    let removedAny: Bool
}

extension CleanupStore {
    /// Removes the confirmed items one after another in their listed order, as one operation: only
    /// from idle, inside one `start(.removing(findingID: first))`. Each item goes through the
    /// single-item step, so the report must still back it and the remover re-validates it under a
    /// write lease. The batch stops at the first item that is not removed, and rescans once at the
    /// end if anything was removed. An item in use pauses it instead, without a rescan.
    func removeBatch(_ intents: [CleanupRemovalIntent]) {
        guard phase == .idle, let first = intents.first else { return }
        publishBatchResult(nil)
        start(.removing(findingID: first.finding.id)) {
            await self.runBatchStretch(intents[...], removedBefore: 0, rescanOwed: false)
        }
    }

    /// Continues the paused batch from its stopped item, which alone is sent acknowledged; every
    /// later item starts unacknowledged again and is re-checked against the report. Only from idle.
    func resumeBatch() {
        guard phase == .idle, let paused = takePausedBatch() else { return }
        let acknowledged = CleanupRemovalIntent(finding: paused.stop.finding, inUseAcknowledged: true)
        start(.removing(findingID: acknowledged.finding.id)) {
            await self.runBatchStretch(
                ([acknowledged] + paused.remaining)[...], removedBefore: paused.removedCount,
                rescanOwed: paused.removedAny
            )
        }
    }

    /// Ends the paused batch where it stopped and rescans once if it owes one. Only from idle.
    func cancelPausedBatch() {
        guard phase == .idle, let paused = takePausedBatch() else { return }
        publishBatchResult(CleanupBatchResult(removedCount: paused.removedCount, stop: paused.stop))
        WegaLog.info(.app, Self.batchStopLogLine(for: paused.stop, home: home))
        if paused.removedAny {
            scan()
        }
    }

    /// Runs `intents` in order inside an operation that already holds `.removing`, counting on from
    /// `removedBefore`, up to the first item that is not removed. An item in use pauses the batch
    /// there; any other end publishes the result and rescans once if anything was removed.
    private func runBatchStretch(
        _ intents: ArraySlice<CleanupRemovalIntent>, removedBefore: Int, rescanOwed: Bool
    ) async {
        var removed = removedBefore
        for (index, intent) in zip(intents.indices, intents) {
            let outcome = await removeItemOfRunningRemoval(intent)
            if outcome == .removed {
                removed += 1
                continue
            }
            let stop = CleanupBatchStop(finding: intent.finding, outcome: outcome)
            if case .needsInUseAcknowledgement = outcome {
                WegaLog.info(.app, Self.batchStopLogLine(for: stop, home: home))
                holdPausedBatch(CleanupPausedBatch(
                    stop: stop, remaining: Array(intents[(index + 1)...]), removedCount: removed,
                    removedAny: rescanOwed || removed > 0
                ))
                return
            }
            WegaLog.warning(.app, Self.batchStopLogLine(for: stop, home: home))
            await endBatch(CleanupBatchResult(removedCount: removed, stop: stop), rescanOwed: rescanOwed)
            return
        }
        await endBatch(CleanupBatchResult(removedCount: removed, stop: nil), rescanOwed: rescanOwed)
    }

    private func endBatch(_ result: CleanupBatchResult, rescanOwed: Bool) async {
        publishBatchResult(result)
        if rescanOwed || result.removedCount > 0 {
            await rescanAfterRemoval()
        }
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
