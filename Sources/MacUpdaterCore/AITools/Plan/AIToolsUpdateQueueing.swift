/// Builds the plan of one plugin's update from a fresh read, and tells what the admission asks for.
public protocol AIToolsUpdatePlanning: Sendable {
    /// `nil` when there is nothing to update. Throws when the state could not be read.
    func plan(for plugin: AIToolsPluginIdentity) async throws -> AIToolsOperationPlan?
    /// `nil` when it could not be told what is installed.
    func installed(_ plugin: AIToolsPluginIdentity) async throws -> AIToolsInstalledFacts?
    func facts(for plugin: AIToolsPluginIdentity) async -> AIToolsAdmissionFacts
}

/// Runs the plans the user agreed to, one after another.
public protocol AIToolsUpdateQueueing: Sendable {
    /// `progress` gets all items in the order of `plans` after every change. Cancelling stops the
    /// running command and starts no further one; the answer then still names every item.
    func run(
        _ plans: [AIToolsOperationPlan],
        consents: [AIToolsUpdateConsent],
        progress: @escaping @Sendable ([AIToolsQueueItem]) -> Void
    ) async -> [AIToolsQueueItem]
}

public struct AIToolsQueueItem: Equatable, Sendable {
    public let plan: AIToolsOperationPlan
    public let state: AIToolsQueueState

    public init(plan: AIToolsOperationPlan, state: AIToolsQueueState) {
        self.plan = plan
        self.state = state
    }
}

public enum AIToolsQueueState: Equatable, Sendable {
    case waiting
    case running
    case ended(AIToolsExecutionEnd)
    /// The queue left the item out without asking the executor.
    case held(AIToolsQueueHold)
}

public enum AIToolsQueueHold: CaseIterable, Equatable, Sendable {
    case cancelled
    /// An earlier item left the catalog both come from in a state that could not be told.
    case sharedCatalogUnknown
    /// The changes or the edits of the installed files could not be checked, so the update runs only on its own.
    case notAllowedInBatch
}
