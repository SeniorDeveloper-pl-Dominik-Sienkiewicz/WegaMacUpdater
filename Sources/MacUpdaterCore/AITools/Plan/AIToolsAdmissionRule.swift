/// What the admission needs to know about one plugin and the plan does not hold. `nil` means that
/// it could not be told, which never lets an update through without the user's own word.
public struct AIToolsAdmissionFacts: Equatable, Sendable {
    /// Whether two places name different sources for the plugin or its catalog.
    public let hasSourceConflict: Bool?
    /// Whether the installed files were edited after the install. `nil` asks the user, because the
    /// client keeps the earlier version's folder for a while; the other two facts refuse then.
    public let hasLocalChanges: Bool?
    /// What the catalog entry asks for before it gives the plugin.
    public let vendorDemands: Set<AIToolsVendorDemand>?

    public init(hasSourceConflict: Bool?, hasLocalChanges: Bool?, vendorDemands: Set<AIToolsVendorDemand>?) {
        self.hasSourceConflict = hasSourceConflict
        self.hasLocalChanges = hasLocalChanges
        self.vendorDemands = vendorDemands
    }
}

public enum AIToolsVendorDemand: CaseIterable, Hashable, Sendable {
    /// A command of the vendor's own has to run.
    case command
    case credentials
}

/// Admits an update of a plugin in the user's scope when nothing about it is in dispute and
/// the user agreed to what could not be checked.
/// It only answers; it never agrees to anything for the user.
public struct AIToolsAdmissionRule: AIToolsAdmitting {
    private let facts: @Sendable (AIToolsPluginIdentity) async -> AIToolsAdmissionFacts

    /// `facts` is asked anew for every decision.
    public init(facts: @escaping @Sendable (AIToolsPluginIdentity) async -> AIToolsAdmissionFacts) {
        self.facts = facts
    }

    public func admission(of plan: AIToolsOperationPlan, consent: AIToolsUpdateConsent?) async -> AIToolsAdmission {
        if let refusal = Self.refusal(of: plan) { return .refused(refusal) }
        let facts = await facts(plan.identity)
        if let refusal = Self.refusal(for: facts) { return .refused(refusal) }

        var points: Set<AIToolsConsentPoint> = []
        if plan.changes.mayBringHooks { points.insert(.hooks) }
        if facts.hasLocalChanges == nil { points.insert(.uncheckedEdits) }
        if let consent, consent.plan == plan { points.subtract(consent.points) }
        return points.isEmpty ? .admitted : .needsConsent(points)
    }

    private static func refusal(of plan: AIToolsOperationPlan) -> AIToolsRefusal? {
        switch plan.identity.scope {
        case .user: break
        case .managed: return .managedScope
        case .project, .local, .other: return .otherScope
        }
        guard AIToolsCatalogName.isAccepted(plan.identity.name),
              AIToolsCatalogName.isAccepted(plan.identity.catalog) else { return .nameNotAccepted }
        switch plan.source.kind {
        case .folder: break
        case .git, .other: if plan.source.address == nil { return .sourceUnknown }
        }
        if plan.installed.version == nil, plan.installed.revision == nil { return .installUnknown }
        return nil
    }

    private static func refusal(for facts: AIToolsAdmissionFacts) -> AIToolsRefusal? {
        guard let hasSourceConflict = facts.hasSourceConflict, let demands = facts.vendorDemands else {
            return .sourceUnknown
        }
        if hasSourceConflict { return .sourceConflict }
        if facts.hasLocalChanges == true { return .localChanges }
        if demands.contains(.command) { return .vendorDemandsCommand }
        if demands.contains(.credentials) { return .vendorDemandsCredentials }
        return nil
    }
}

private extension AIToolsContentChanges {
    /// A changed hook is new code just like an added one.
    var mayBringHooks: Bool {
        !isComplete || changes.contains { $0.part == .hook && $0.kind != .removed }
    }
}
