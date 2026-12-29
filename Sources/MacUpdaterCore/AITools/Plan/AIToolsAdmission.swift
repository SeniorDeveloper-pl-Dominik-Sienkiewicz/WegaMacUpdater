/// Decides whether one planned operation may run.
public protocol AIToolsAdmitting: Sendable {
    /// `hookConsent` counts only for the plan it was given for.
    func admission(of plan: AIToolsOperationPlan, hookConsent: AIToolsHookConsent?) async -> AIToolsAdmission
}

public enum AIToolsAdmission: Equatable, Sendable {
    case admitted
    /// Nothing stands in the way except new or changed hooks the user has not agreed to yet, or
    /// hooks that an incomplete comparison cannot rule out.
    case needsHookConsent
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

/// The user's agreement to the hooks shown with one plan.
public struct AIToolsHookConsent: Equatable, Sendable {
    public let plan: AIToolsOperationPlan

    public init(plan: AIToolsOperationPlan) {
        self.plan = plan
    }
}
