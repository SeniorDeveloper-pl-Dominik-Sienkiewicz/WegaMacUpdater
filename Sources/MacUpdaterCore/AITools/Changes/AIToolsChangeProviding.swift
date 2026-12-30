import Foundation

/// Reads and changes the items of one method. The executor calls it; no screen does.
public protocol AIToolsChangeProviding: Sendable {
    /// A fresh read. It changes nothing on this Mac, also not a client's own files.
    func finding(for target: AIToolsChangeTarget) async throws -> AIToolsChangeFinding

    /// Makes the change of an approved plan whose start is saved. Cancelling stops it.
    func perform(
        _ plan: AIToolsChangePlan, operation: UUID, progress: @escaping @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd

    /// What is installed after the change. `nil` when that could not be told, also when the item's
    /// record and content disagree or when something beside the item changed.
    func state(after plan: AIToolsChangePlan) async throws -> AIToolsChangeState?

    /// What is installed now, for an operation that an earlier launch left open. It runs no command
    /// that could change anything.
    func state(of item: AIToolsItem) async throws -> AIToolsChangeState?
}

public struct AIToolsTransferProgress: Equatable, Sendable {
    public let completedBytes: Int64
    /// `nil` while the size is not known; the transfer still goes on.
    public let totalBytes: Int64?

    public init(completedBytes: Int64, totalBytes: Int64?) {
        self.completedBytes = completedBytes
        self.totalBytes = totalBytes
    }
}

public enum AIToolsChangeCommandEnd: CaseIterable, Equatable, Sendable {
    case done
    case failed
    case unexpectedAnswer
    case tooLong
    /// Wega stopped waiting. For a server that works on by itself this does not say that it stopped.
    case stopped
    case connectionLost
    case couldNotStart
}

/// Keeps private copies of what a change replaces.
public protocol AIToolsRecoveryCopying: Sendable {
    /// Returns only once the copy is complete and proved equal to the original.
    func makeCopy(of material: AIToolsRecoveryMaterial, for operation: UUID) async throws(AIToolsChangeBlock)
    /// Called after every started change that is not proved to have left things as they were: remembers
    /// what is there now, so that a later edit is seen before the copy is put back. `verified` is what
    /// the read after the change gave, `nil` when that could not be told.
    func rememberResult(
        of material: AIToolsRecoveryMaterial, for operation: UUID, verified: AIToolsChangeState?
    ) async
}

/// How a request to make one change ended.
public enum AIToolsChangeEnd: Equatable, Sendable {
    /// Nothing was changed.
    case notStarted(AIToolsChangeHalt)
    /// The outcome says what is installed, `command` how the change itself ended.
    case ended(AIToolsOperationOutcome, command: AIToolsChangeCommandEnd)
}

public enum AIToolsChangeHalt: Equatable, Sendable {
    case stopped
    /// Another change has not ended yet.
    case alreadyRunning
    case stateUnreadable
    /// The fresh read no longer gives the plan the user saw.
    case changed
    case needsConsent
    case blocked(AIToolsChangeBlock)
    case startNotSaved
    /// An earlier change of this item has no known end. The next launch reads what became of it.
    case earlierChangeOpen
}

public enum AIToolsChangeStep: Equatable, Sendable {
    case checking
    case copying
    case changing(AIToolsTransferProgress?)
    case verifying
}
