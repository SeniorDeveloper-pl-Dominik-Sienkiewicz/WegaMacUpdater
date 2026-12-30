/// Runs approved plans through one executor, one after another.
///
/// All plugins share Claude Code's list of installs, so one queue lets one run through at a time and
/// the app keeps a single queue. A run called meanwhile waits for its turn, also when it is cancelled.
public final class AIToolsUpdateQueue: AIToolsUpdateQueueing {
    typealias Execute = @Sendable (AIToolsOperationPlan, AIToolsUpdateConsent?) async -> AIToolsExecutionEnd

    private let execute: Execute
    private let turn = ProcessLimiter(limit: 1)

    public convenience init(executor: AIToolsPlanExecutor) {
        self.init { await executor.run($0, consent: $1) }
    }

    init(execute: @escaping Execute) {
        self.execute = execute
    }

    public func run(
        _ plans: [AIToolsOperationPlan],
        consents: [AIToolsUpdateConsent],
        progress: @escaping @Sendable ([AIToolsQueueItem]) -> Void
    ) async -> [AIToolsQueueItem] {
        guard !plans.isEmpty else { return [] }
        var items = plans.map { plan in
            let hasUncheckedEdits = consents.contains { $0.plan == plan && $0.points.contains(.uncheckedEdits) }
            let isHeld = plans.count > 1 && (!plan.isAllowedInBatch || hasUncheckedEdits)
            return AIToolsQueueItem(plan: plan, state: isHeld ? .held(.notAllowedInBatch) : .waiting)
        }
        func change(_ index: Int, to state: AIToolsQueueState) {
            items[index] = AIToolsQueueItem(plan: items[index].plan, state: state)
            progress(items)
        }
        progress(items)

        await turn.acquire()
        var unknownCatalogs: Set<String> = []
        for index in items.indices where items[index].state == .waiting {
            let plan = items[index].plan
            if Task.isCancelled {
                change(index, to: .held(.cancelled))
            } else if unknownCatalogs.contains(plan.identity.catalog) {
                change(index, to: .held(.sharedCatalogUnknown))
            } else {
                change(index, to: .running)
                let end = await execute(plan, consents.first { $0.plan == plan })
                if end.leavesCatalogUnknown { unknownCatalogs.insert(plan.identity.catalog) }
                change(index, to: .ended(end))
            }
        }
        await turn.release()
        return items
    }
}

private extension AIToolsExecutionEnd {
    /// Whether nobody can tell any more what the catalog holds or what its next update would install.
    var leavesCatalogUnknown: Bool {
        switch self {
        case .notStarted(let block): block.leavesCatalogUnknown
        // Nothing ran.
        case .ended(_, command: .couldNotStart): false
        // The read after the command proved nothing, or showed that the command installs something
        // else than the catalog's copy announced.
        case .ended(.unconfirmed, _), .ended(.otherTarget, _): true
        // The command was cut off, perhaps while it was changing the catalog's copy.
        case .ended(_, command: .tooLong), .ended(_, command: .stopped): true
        // Only the planned version in place shows that such a command did its work.
        case .ended(let outcome, command: .unexpectedAnswer): outcome != .updated
        // The command ended by itself, and the next item is compared with a fresh read anyway.
        case .ended(_, command: .done), .ended(_, command: .failed): false
        }
    }
}

private extension AIToolsExecutionBlock {
    var leavesCatalogUnknown: Bool {
        switch self {
        // Somebody else's command is changing it right now.
        case .alreadyRunning: true
        case .stopped, .noCommand, .stateUnreadable, .changed, .needsConsent, .refused, .startNotSaved,
             .earlierChangeOpen: false
        }
    }
}
