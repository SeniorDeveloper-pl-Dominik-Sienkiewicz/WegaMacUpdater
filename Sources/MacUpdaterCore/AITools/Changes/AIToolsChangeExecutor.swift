import Foundation
import Synchronization

/// Makes one confirmed change of a skill, a uv tool or a model: a fresh read, a saved start, a private
/// copy where one is due, the change, and a read that alone decides the outcome. It never repeats a
/// change by itself.
///
/// The app keeps a single executor, which lets one change through at a time.
public final class AIToolsChangeExecutor: Sendable {
    private let provider: @Sendable (AIToolsChangeTarget) -> (any AIToolsChangeProviding)?
    private let copies: any AIToolsRecoveryCopying
    private let journal: AIToolsOperationJournal
    private let now: @Sendable () -> Date
    private let isRunning = Mutex(false)

    public init(
        provider: @escaping @Sendable (AIToolsChangeTarget) -> (any AIToolsChangeProviding)?,
        copies: any AIToolsRecoveryCopying, journal: AIToolsOperationJournal,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.provider = provider
        self.copies = copies
        self.journal = journal
        self.now = now
    }

    /// `consents` count only for this very plan. Cancelling stops the change; what is installed is
    /// then still read and recorded.
    public func run(
        _ plan: AIToolsChangePlan, consents: Set<AIToolsChangeConsent>,
        progress: @escaping @Sendable (AIToolsChangeStep) -> Void
    ) async -> AIToolsChangeEnd {
        let isFirst = isRunning.withLock { running in
            defer { running = true }
            return !running
        }
        guard isFirst else { return .notStarted(.alreadyRunning) }
        defer { isRunning.withLock { $0 = false } }

        // A diagnostics trace would record arguments, addresses and answers.
        return await UpdateDiagnostics.$current.withValue(nil) {
            let end = await execute(plan, consents: consents, progress: progress)
            if case .notStarted(let halt) = end {
                WegaLog.info(.process, "AI tools change not started: \(halt)")
            }
            return end
        }
    }

    private func execute(
        _ plan: AIToolsChangePlan, consents: Set<AIToolsChangeConsent>,
        progress: @escaping @Sendable (AIToolsChangeStep) -> Void
    ) async -> AIToolsChangeEnd {
        guard plan.consents.isSubset(of: consents) else { return .notStarted(.needsConsent) }
        guard let provider = provider(plan.target) else { return .notStarted(.blocked(.notSupported)) }

        progress(.checking)
        if let halt = await halt(of: plan, provider) { return .notStarted(halt) }

        let operation: UUID
        do {
            operation = try await journal.start(plan, at: now())
        } catch {
            Self.logFailure("start could not be saved", error)
            return .notStarted(error as? AIToolsOperationJournalError == .earlierAttemptOpen ? .earlierChangeOpen : .startNotSaved)
        }
        if let halt = await prepare(plan, operation: operation, progress: progress) {
            await finish(operation, as: .unchanged)
            return .notStarted(halt)
        }

        progress(.changing(nil))
        let command = await provider.perform(plan, operation: operation) { progress(.changing($0)) }
        progress(.verifying)
        // A cancelled task could neither read nor record what the change left behind.
        return await Task { await settle(plan, provider, operation: operation, command: command) }.value
    }

    // MARK: - Before the change

    private func halt(of plan: AIToolsChangePlan, _ provider: any AIToolsChangeProviding) async -> AIToolsChangeHalt? {
        do {
            let finding = try await provider.finding(for: plan.target)
            guard !Task.isCancelled else { return .stopped }
            return switch finding {
            case .ready(plan): nil
            case .ready, .nothingToUpdate: .changed
            case .blocked(let block): .blocked(block)
            }
        } catch {
            if Task.isCancelled || error is CancellationError { return .stopped }
            Self.logFailure("fresh read failed", error)
            return .stateUnreadable
        }
    }

    /// The private copy and the saved `running`. Nothing is replaced yet when this halts.
    private func prepare(
        _ plan: AIToolsChangePlan, operation: UUID, progress: @Sendable (AIToolsChangeStep) -> Void
    ) async -> AIToolsChangeHalt? {
        do {
            if let material = plan.recovery {
                progress(.copying)
                try await copies.makeCopy(of: material, for: operation)
                try await journal.advance(operation, to: .copyMade)
            }
            guard !Task.isCancelled else { return .stopped }
            try await journal.advance(operation, to: .running)
            return nil
        } catch let block as AIToolsChangeBlock {
            return Task.isCancelled ? .stopped : .blocked(block)
        } catch {
            Self.logFailure("step could not be saved", error, operation: operation)
            return .startNotSaved
        }
    }

    // MARK: - After the change

    private func settle(
        _ plan: AIToolsChangePlan, _ provider: any AIToolsChangeProviding, operation: UUID,
        command: AIToolsChangeCommandEnd
    ) async -> AIToolsChangeEnd {
        // Only tells a later launch how far this one got; the outcome does not depend on it.
        try? await journal.advance(operation, to: .verifying)
        let (outcome, state) = await outcome(of: plan, provider, operation: operation, command: command)
        WegaLog.log(
            .info, .process, "AI tools change by \(plan.method): \(outcome.rawValue), command \(command)",
            operationID: operation
        )
        if outcome.mayHaveChanged, let material = plan.recovery {
            await copies.rememberResult(of: material, for: operation, verified: state)
        }
        await finish(operation, as: outcome)
        if outcome == .updated, case .undo(let earlier) = plan.target {
            do {
                try await journal.markUndone(earlier)
            } catch {
                Self.logFailure("undone change could not be marked", error, operation: operation)
            }
        }
        return .ended(outcome, command: command)
    }

    private func outcome(
        of plan: AIToolsChangePlan, _ provider: any AIToolsChangeProviding, operation: UUID,
        command: AIToolsChangeCommandEnd
    ) async -> (outcome: AIToolsOperationOutcome, state: AIToolsChangeState?) {
        guard command != .couldNotStart else { return (.failed, nil) }
        do {
            let state = try await provider.state(after: plan)
            let outcome: AIToolsOperationOutcome = if case .undo = plan.target {
                .provenUndo(by: state, previous: plan.installed, candidate: plan.candidate)
            } else {
                .proven(by: state, previous: plan.installed, candidate: plan.candidate)
            }
            guard outcome == .unchanged else { return (outcome, state) }
            if command == .failed { return (.failed, state) }
            return (plan.method == .ollama && Self.mayFinishLater(command) ? .unconfirmed : .unchanged, state)
        } catch {
            Self.logFailure("read after the change failed", error, operation: operation)
            return (.unconfirmed, nil)
        }
    }

    /// Whether the Ollama server may still download although Wega no longer hears of it.
    private static func mayFinishLater(_ command: AIToolsChangeCommandEnd) -> Bool {
        switch command {
        case .stopped, .tooLong, .connectionLost, .unexpectedAnswer: true
        case .done, .failed, .couldNotStart: false
        }
    }

    private func finish(_ operation: UUID, as outcome: AIToolsOperationOutcome) async {
        do {
            try await journal.finish(operation, as: outcome, at: now())
        } catch {
            Self.logFailure("outcome could not be saved", error, operation: operation)
        }
    }

    /// The kind of error is its domain and code; its text can hold a path.
    private static func logFailure(_ what: String, _ error: any Error, operation: UUID? = nil) {
        let nsError = error as NSError
        WegaLog.log(
            .warning, .process, "AI tools change: \(what): \(nsError.domain), code \(nsError.code)", operationID: operation
        )
    }
}
