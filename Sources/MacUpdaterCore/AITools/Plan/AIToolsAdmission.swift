/// Decides whether one planned operation may run.
public protocol AIToolsAdmitting: Sendable {
    /// `consent` counts only for the plan and the points it was given for.
    func admission(of plan: AIToolsOperationPlan, consent: AIToolsUpdateConsent?) async -> AIToolsAdmission
}

public enum AIToolsAdmission: Equatable, Sendable {
    case admitted
    /// Nothing stands in the way except what the user has not agreed to yet; only that is listed.
    case needsConsent(Set<AIToolsConsentPoint>)
    case refused(AIToolsRefusal)
}

public enum AIToolsRefusal: CaseIterable, Equatable, Sendable {
    case managedScope
    /// A project, local or unknown scope.
    case otherScope
    case nameNotAccepted
    case sourceUnknown
    case sourceConflict
    case installUnknown
    case localChanges
    case vendorDemandsCommand
    case vendorDemandsCredentials
}

/// What the user has to agree to on its own, beside the update itself.
public enum AIToolsConsentPoint: CaseIterable, Hashable, Sendable {
    /// New or changed hooks, or hooks that an incomplete comparison cannot rule out.
    case hooks
    /// It could not be told whether the installed files were edited after the install.
    case uncheckedEdits
}

/// The user's agreement to the points shown with one plan.
public struct AIToolsUpdateConsent: Equatable, Sendable {
    public let points: Set<AIToolsConsentPoint>
    public let plan: AIToolsOperationPlan

    public init(points: Set<AIToolsConsentPoint>, plan: AIToolsOperationPlan) {
        self.points = points
        self.plan = plan
    }
}
