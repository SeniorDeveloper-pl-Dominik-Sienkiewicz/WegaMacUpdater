import Foundation

/// Keeps the operations on AI tools across a crash or a restart.
public protocol AIToolsOperationJournaling: Sendable {
    /// Returns only once the start is saved. When it throws, the operation must not begin.
    func start(_ plan: AIToolsOperationPlan, at time: Date) async throws -> UUID
    func finish(_ operation: UUID, as outcome: AIToolsOperationOutcome, at time: Date) async throws
}

/// How a started operation ended. The raw value is saved, so it never changes.
public enum AIToolsOperationOutcome: String, CaseIterable, Equatable, Sendable, Codable {
    /// The planned candidate is installed.
    case updated
    /// What was installed before is still installed.
    case unchanged
    /// Something else than the planned candidate is installed.
    case otherTarget
    case failed
    /// What is installed now could not be told.
    case unconfirmed
}
