import Foundation

/// Settles the changes of skills, uv tools and models that an earlier launch left open, by a read of
/// what is installed. It changes nothing.
public struct AIToolsInterruptedChanges: Sendable {
    private let journal: AIToolsOperationJournal
    private let provider: @Sendable (AIToolsItem) -> (any AIToolsChangeProviding)?
    private let now: @Sendable () -> Date

    public init(
        journal: AIToolsOperationJournal,
        provider: @escaping @Sendable (AIToolsItem) -> (any AIToolsChangeProviding)?,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.journal = journal
        self.provider = provider
        self.now = now
    }

    /// One that could not be saved stays open for the next launch. Throws when the journal cannot be
    /// read, or on cancellation, which settles nothing more.
    public func settle() async throws {
        for operation in try await journal.interrupted() {
            guard let item = operation.changedItem else { continue }
            let state = try await state(of: item, operation: operation.id)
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

    private func state(of item: AIToolsItem, operation: UUID) async throws -> AIToolsChangeState? {
        do {
            let state = try await provider(item)?.state(of: item)
            try Task.checkCancellation()
            return state
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            // The text of an error can hold a path.
            let nsError = error as NSError
            WegaLog.log(
                .warning, .app, "Interrupted AI tools change: read failed: \(nsError.domain), code \(nsError.code)",
                operationID: operation
            )
            return nil
        }
    }
}
