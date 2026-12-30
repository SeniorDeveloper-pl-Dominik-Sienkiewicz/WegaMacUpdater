/// One update of one plugin, as the preview shows it and the execution runs it. Only
/// ``AIToolsPlanner`` makes one from a check.
public struct AIToolsOperationPlan: Equatable, Sendable {
    public let identity: AIToolsPluginIdentity
    public let source: AIToolsCatalogSource
    public let installed: AIToolsInstalledFacts
    public let candidate: AIToolsFact
    public let evidence: AIToolsEvidence
    public let method: AIToolsUpdateMethod
    public let changes: AIToolsContentChanges

    package init(
        identity: AIToolsPluginIdentity,
        source: AIToolsCatalogSource,
        installed: AIToolsInstalledFacts,
        candidate: AIToolsFact,
        evidence: AIToolsEvidence,
        method: AIToolsUpdateMethod,
        changes: AIToolsContentChanges
    ) {
        self.identity = identity
        self.source = source
        self.installed = installed
        self.candidate = candidate
        self.evidence = evidence
        self.method = method
        self.changes = changes
    }

    /// Claude Code keeps no way back to the version it replaces.
    public var canBeUndone: Bool { false }

    /// An update whose changes could not all be compared is only ever run on its own.
    public var isAllowedInBatch: Bool { changes.isComplete }

    /// What a fresh read of the same plugin shows differently; `fresh` is `nil` when it gives no
    /// plan. The plan may run only when this is empty.
    public func differences(from fresh: AIToolsOperationPlan?) -> [AIToolsPlanDifference] {
        guard let fresh else { return [.nothingToPlan] }
        let checks: [(isSame: Bool, difference: AIToolsPlanDifference)] = [
            (identity.claudeKey == fresh.identity.claudeKey, .plugin),
            (identity.scope == fresh.identity.scope, .scope),
            (source == fresh.source, .source),
            (installed == fresh.installed, .installed),
            (candidate == fresh.candidate, .candidate),
            (changes == fresh.changes, .changes),
        ]
        return checks.filter { !$0.isSame }.map(\.difference)
    }
}

public enum AIToolsPlanDifference: CaseIterable, Equatable, Sendable {
    /// There is no update to plan any more.
    case nothingToPlan
    case plugin
    case scope
    case source
    case installed
    case candidate
    case changes
}

/// Where a catalog comes from, as far as it may be shown.
public struct AIToolsCatalogSource: Equatable, Sendable {
    public let kind: AIToolsCatalogKind
    /// Host and path; `nil` for a folder or when unknown.
    public let address: String?

    public init(kind: AIToolsCatalogKind, address: String?) {
        self.kind = kind
        self.address = address
    }
}

public enum AIToolsUpdateMethod: Equatable, Sendable {
    /// Claude Code's own command updates the plugin.
    case claudeCode
}
