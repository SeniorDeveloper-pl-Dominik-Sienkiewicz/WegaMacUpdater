import Foundation

/// What a change is asked for: the newest copy of an item, or what was there before an earlier change.
public enum AIToolsChangeTarget: Hashable, Sendable {
    case update(AIToolsItem)
    case undo(UUID)
}

/// What is installed of a skill, a uv tool or a model.
public struct AIToolsChangeState: Equatable, Sendable {
    public let version: String?
    /// A commit, a content hash or a digest. A revision has no order.
    public let revision: String?

    /// A text without the form of a version or a revision is dropped: it could hold a path or an address.
    public init(version: String? = nil, revision: String? = nil) {
        self.version = AIToolsOperationRecord.versionLabel(version)
        self.revision = revision.flatMap { Self.isRevision($0) ? $0.lowercased() : nil }
    }

    private static func isRevision(_ text: String) -> Bool {
        AIToolsRevision.hasForm(text) || (text.count == 64 && text.allSatisfy { $0.isASCII && $0.isHexDigit })
    }
}

/// How the change is made. Each kind has one provider.
public enum AIToolsChangeMethod: CaseIterable, Equatable, Sendable {
    case skillsCLI
    case git
    case uv
    case ollama
    case geminiCLI
    /// Puts back the private copy made before an earlier change.
    case restore
}

/// What the user has to agree to beside the change itself.
public enum AIToolsChangeConsent: CaseIterable, Hashable, Sendable {
    /// What the new copy holds cannot be shown before it is installed.
    case uncheckedContent
    case unknownTransferSize
}

/// What has to be copied aside so that the change can be taken back. It holds paths, so it is kept in memory only.
public struct AIToolsRecoveryScope: Equatable, Sendable {
    /// The canonical folder of the item.
    public let folder: String
    /// The file that records the item, and the item's key in it.
    public let lockFile: String
    public let lockKey: String

    public init(folder: String, lockFile: String, lockKey: String) {
        self.folder = folder
        self.lockFile = lockFile
        self.lockKey = lockKey
    }
}

/// One change of one item, as shown to the user. It is never altered: a fresh read either gives an
/// equal plan or the change does not start.
public struct AIToolsChangePlan: Equatable, Sendable {
    public let target: AIToolsChangeTarget
    public let item: AIToolsItem
    public let method: AIToolsChangeMethod
    public let installed: AIToolsChangeState
    /// `nil` when nobody can tell in advance what comes; any other state then counts as updated.
    public let candidate: AIToolsChangeState?
    public let consents: Set<AIToolsChangeConsent>
    /// `nil` when the change cannot be taken back, so nothing may promise that it can.
    public let recovery: AIToolsRecoveryScope?
    /// What else the read found and must still hold, such as fingerprints of the neighbouring items.
    /// It is never shown, logged or saved.
    public let evidence: [String]

    public init(
        target: AIToolsChangeTarget, item: AIToolsItem, method: AIToolsChangeMethod, installed: AIToolsChangeState,
        candidate: AIToolsChangeState?, consents: Set<AIToolsChangeConsent> = [],
        recovery: AIToolsRecoveryScope? = nil, evidence: [String] = []
    ) {
        self.target = target
        self.item = item
        self.method = method
        self.installed = installed
        self.candidate = candidate
        self.consents = consents
        self.recovery = recovery
        self.evidence = evidence
    }
}

public enum AIToolsChangeFinding: Equatable, Sendable {
    case ready(AIToolsChangePlan)
    case nothingToUpdate
    case blocked(AIToolsChangeBlock)

    /// The same finding, unless a saved rule keeps this update away. An undo is not an update, so no
    /// rule stops it.
    public func respecting(_ rules: [String: UpdatePolicyEntry]) -> AIToolsChangeFinding {
        guard case .ready(let plan) = self, case .update = plan.target else { return self }
        let offered = plan.candidate.flatMap { candidate in
            candidate.version.map(AIToolsFact.version) ?? candidate.revision.map(AIToolsFact.revision)
        }
        return AIToolsItemRules.hides(plan.item, offering: offered, rules: rules) ? .blocked(.heldByRule) : self
    }
}

/// Why Wega leaves an item as it is.
public enum AIToolsChangeBlock: Error, Equatable, Sendable {
    case itemMissing
    case unreadable
    /// Wega has no way of changing this kind of item.
    case notSupported
    case heldByRule

    // The program that makes the change.
    case toolMissing
    /// Wega was not checked with this version of the program.
    case toolVersionUnchecked

    // Skills.
    case localChanges
    case noBasis(AIToolsSkillNoBasis)
    case recordUnreadable

    // The user's own Git repository.
    case noTrackedBranch
    case diverged
    case repositoryShared
    case repositoryHooks
    case offline
    case accessDenied
    case sourceGone

    // Models.
    case serverNotRunning
    case cloudModel
    case ownVariant
    case postponed([PostponeReason])

    // The private copy.
    case copyTooLarge
    case noSpaceForCopy
    case copyNotVerified

    // Taking a change back.
    case copyGone
    case copyDamaged
    /// Nobody noted what the change left behind, so a later edit could not be told from it.
    case resultUnknown
    case editedLater
    case newerOperation
    case permissionsChanged
}
