import MacUpdaterCore

/// What an update of the chosen plugins would do, and what the user has agreed to so far.
struct AIToolsUpdatePreview: Equatable {
    enum Finding: Equatable {
        /// The points are what the user has to agree to first.
        case planned(AIToolsOperationPlan, asksFor: Set<AIToolsConsentPoint>)
        case refused(AIToolsOperationPlan, AIToolsRefusal)
        /// Chosen together with others, but something about it could not be checked.
        case onlyAlone(AIToolsOperationPlan, AloneReason)
        case nothingToUpdate
        case unreadable

        init(_ plan: AIToolsOperationPlan, admission: AIToolsAdmission, isAlone: Bool) {
            var points: Set<AIToolsConsentPoint> = plan.changes.isComplete ? [] : [.hooks]
            switch admission {
            case .refused(let refusal):
                self = .refused(plan, refusal)
                return
            case .needsConsent(let missing): points.formUnion(missing)
            case .admitted: break
            }
            if !isAlone, !plan.isAllowedInBatch {
                self = .onlyAlone(plan, .unverifiedChanges)
            } else if !isAlone, points.contains(.uncheckedEdits) {
                self = .onlyAlone(plan, .uncheckedEdits)
            } else {
                self = .planned(plan, asksFor: points)
            }
        }
    }

    enum AloneReason: Equatable { case unverifiedChanges, uncheckedEdits }

    struct Entry: Equatable, Identifiable {
        let plugin: AIToolsPluginIdentity
        let finding: Finding

        var id: AIToolsPluginIdentity { plugin }
    }

    let entries: [Entry]
    /// At most one for each plan, with the points ticked so far.
    private(set) var consents: [AIToolsUpdateConsent] = []

    init(entries: [Entry]) {
        self.entries = entries
    }

    /// The plans shown here, in their order. The run gets all of them or does not begin.
    var plans: [AIToolsOperationPlan] { planned.map(\.plan) }

    var asksForConsent: Bool { planned.contains { !$0.points.isEmpty } }

    var isAgreed: Bool {
        !planned.isEmpty && planned.allSatisfy { planned in
            planned.points.allSatisfy { isGiven($0, for: planned.plan) }
        }
    }

    func isGiven(_ point: AIToolsConsentPoint, for plan: AIToolsOperationPlan) -> Bool {
        consents.contains { $0.plan == plan && $0.points.contains(point) }
    }

    /// Ignores a consent that nothing shown here asks for.
    mutating func set(_ point: AIToolsConsentPoint, for plan: AIToolsOperationPlan, given: Bool) {
        guard planned.contains(where: { $0.plan == plan && $0.points.contains(point) }) else { return }
        var points = consents.first { $0.plan == plan }?.points ?? []
        if given { points.insert(point) } else { points.remove(point) }
        consents.removeAll { $0.plan == plan }
        if !points.isEmpty { consents.append(AIToolsUpdateConsent(points: points, plan: plan)) }
    }

    private var planned: [(plan: AIToolsOperationPlan, points: Set<AIToolsConsentPoint>)] {
        entries.compactMap { entry in
            guard case .planned(let plan, let points) = entry.finding else { return nil }
            return (plan, points)
        }
    }
}
