import MacUpdaterCore

/// The user's agreement to one thing about one plan. A plan that differs in anything needs its own.
struct AIToolsUpdateConsent: Equatable {
    enum Kind: Equatable {
        case hooks
        /// The changes could not all be compared, so they may hold hooks nobody has seen.
        case unverifiedChanges
    }

    let kind: Kind
    let plan: AIToolsOperationPlan
}

/// What an update of the chosen plugins would do, and what the user has agreed to so far.
struct AIToolsUpdatePreview: Equatable {
    enum Finding: Equatable {
        case planned(AIToolsOperationPlan, asksForHooks: Bool)
        case refused(AIToolsOperationPlan, AIToolsRefusal)
        /// Chosen together with others, but its changes could not all be compared.
        case onlyAlone(AIToolsOperationPlan)
        case nothingToUpdate
        case unreadable

        init(_ plan: AIToolsOperationPlan, admission: AIToolsAdmission, isAlone: Bool) {
            if case .refused(let refusal) = admission {
                self = .refused(plan, refusal)
            } else if !isAlone, !plan.isAllowedInBatch {
                self = .onlyAlone(plan)
            } else {
                self = .planned(plan, asksForHooks: admission == .needsHookConsent)
            }
        }
    }

    struct Entry: Equatable, Identifiable {
        let plugin: AIToolsPluginIdentity
        let finding: Finding

        var id: AIToolsPluginIdentity { plugin }

        /// What the user has to agree to before this plugin may be updated.
        var neededConsents: [AIToolsUpdateConsent] {
            guard case .planned(let plan, let asksForHooks) = finding else { return [] }
            var kinds: [AIToolsUpdateConsent.Kind] = []
            if !plan.changes.isComplete { kinds.append(.unverifiedChanges) }
            if asksForHooks, plan.changes.isComplete || plan.changes.bringsKnownHooks { kinds.append(.hooks) }
            return kinds.map { AIToolsUpdateConsent(kind: $0, plan: plan) }
        }
    }

    let entries: [Entry]
    private(set) var consents: [AIToolsUpdateConsent] = []

    init(entries: [Entry]) {
        self.entries = entries
    }

    /// Whether anything here can be updated once the user agrees.
    var hasPlans: Bool { entries.contains { if case .planned = $0.finding { true } else { false } } }

    /// The plans to run: those shown here with every consent they need.
    var agreedPlans: [AIToolsOperationPlan] { agreed.map(\.plan) }

    /// The consents the queue gets, only for plans it runs.
    var hookConsents: [AIToolsHookConsent] {
        agreed.filter(\.asksForHooks).map { AIToolsHookConsent(plan: $0.plan) }
    }

    func isGiven(_ consent: AIToolsUpdateConsent) -> Bool { consents.contains(consent) }

    /// Ignores a consent that nothing shown here asks for.
    mutating func set(_ consent: AIToolsUpdateConsent, given: Bool) {
        consents.removeAll { $0 == consent }
        guard given, entries.contains(where: { $0.neededConsents.contains(consent) }) else { return }
        consents.append(consent)
    }

    private var agreed: [(plan: AIToolsOperationPlan, asksForHooks: Bool)] {
        entries.compactMap { entry in
            guard case .planned(let plan, let asksForHooks) = entry.finding,
                  entry.neededConsents.allSatisfy(isGiven) else { return nil }
            return (plan, asksForHooks)
        }
    }
}

private extension AIToolsContentChanges {
    var bringsKnownHooks: Bool { changes.contains { $0.part == .hook && $0.kind != .removed } }
}
