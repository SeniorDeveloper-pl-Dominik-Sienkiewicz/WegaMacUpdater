import Foundation

/// Settles the changes of skills, uv tools and models that an earlier launch left open, by a read of
/// what is installed. It starts no program. The one thing it may change is a skill whose undo was cut
/// between its two steps: that undo is finished, or the skill gets back what it had.
public struct AIToolsInterruptedChanges: Sendable {
    private let journal: AIToolsOperationJournal
    private let restore: AIToolsRestoreProvider?
    private let provider: @Sendable (AIToolsItem) -> (any AIToolsChangeProviding)?
    private let now: @Sendable () -> Date

    /// Without `restore` no copy is asked, so an update that ended unseen cannot be taken back.
    public init(
        journal: AIToolsOperationJournal,
        provider: @escaping @Sendable (AIToolsItem) -> (any AIToolsChangeProviding)?,
        restore: AIToolsRestoreProvider? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.restore = restore
        self.journal = journal
        self.provider = provider
        self.now = now
    }

    /// One that could not be saved stays open for the next launch. Throws when the journal cannot be
    /// read, or on cancellation, which settles nothing more.
    public func settle() async throws {
        for operation in try await journal.interrupted() {
            guard let item = operation.changedItem else { continue }
            let state = operation.mayHaveStarted ? try await state(of: item, operation: operation) : nil
            if operation.undoes == nil, operation.mayHaveStarted, operation.outcome(settledBy: state).mayHaveChanged {
                await restore?.rememberResult(of: operation.id, verified: state)
            }
            do {
                let outcome = try await journal.settle(operation.id, state: state, at: now())
                WegaLog.log(.info, .app, "Interrupted AI tools change settled: \(outcome.rawValue)", operationID: operation.id)
                if outcome == .updated, let undone = operation.undoes { try await journal.markUndone(undone) }
            } catch is AIToolsOperationJournalError {
                // The journal logs what it could not save; anything else was settled meanwhile.
                continue
            }
        }
    }

    private func state(of item: AIToolsItem, operation: AIToolsOperationRecord) async throws -> AIToolsChangeState? {
        do {
            let state = if let undone = operation.undoes, let restore {
                try await restore.settledState(ofUndoing: undone)
            } else {
                try await provider(item)?.state(of: item)
            }
            try Task.checkCancellation()
            return state
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            // The text of an error can hold a path.
            let nsError = error as NSError
            WegaLog.log(
                .warning, .app, "Interrupted AI tools change: read failed: \(nsError.domain), code \(nsError.code)",
                operationID: operation.id
            )
            return nil
        }
    }
}
