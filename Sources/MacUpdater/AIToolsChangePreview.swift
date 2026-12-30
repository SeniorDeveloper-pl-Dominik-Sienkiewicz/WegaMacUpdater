import MacUpdaterCore

/// What one change would do, and what the user has agreed to so far.
struct AIToolsChangePreview: Equatable {
    /// `item` names the item for a change that is taken back; `nil` when the page did not tell it.
    struct Request: Equatable {
        let target: AIToolsChangeTarget
        let item: AIToolsItem?
        let source: AIToolsSource
    }

    let request: Request
    let finding: AIToolsChangeFinding
    private(set) var consents: Set<AIToolsChangeConsent> = []

    init(request: Request, finding: AIToolsChangeFinding) {
        self.request = request
        self.finding = finding
    }

    var plan: AIToolsChangePlan? {
        if case .ready(let plan) = finding { plan } else { nil }
    }

    var item: AIToolsItem? {
        if let plan { return plan.item }
        if case .update(let item) = request.target { return item }
        return request.item
    }

    var isAgreed: Bool { plan?.consents.isSubset(of: consents) ?? false }

    /// Ignores a consent that the plan does not ask for.
    mutating func set(_ consent: AIToolsChangeConsent, given: Bool) {
        guard let plan, plan.consents.contains(consent) else { return }
        if given { consents.insert(consent) } else { consents.remove(consent) }
    }
}

/// A sentence built anew each time it is shown, so it follows a change of the language.
struct AIToolsChangeNote: Equatable {
    private let build: @Sendable () -> String

    init(_ build: @escaping @Sendable () -> String) {
        self.build = build
    }

    var text: String { build() }

    static func == (left: Self, right: Self) -> Bool { left.text == right.text }
}

/// How the one change of a run ended.
struct AIToolsChangeResult: Equatable {
    let plan: AIToolsChangePlan
    let end: AIToolsChangeEnd
    /// What else the user has to know, such as which agents have to connect to a server again.
    var note: AIToolsChangeNote?

    /// The restored version as a rule that holds it; only after a proven undo of a known version.
    var pin: AIToolsRuleChoice? {
        guard case .undo = plan.target, case .ended(.updated, _) = end, let restored = plan.candidate else { return nil }
        // A label that both sides share would not keep the other one away.
        let version = restored.version == plan.installed.version ? nil : restored.version
        return (version ?? restored.revision ?? restored.version).map { .pin($0, exact: true) }
    }

    /// Whether something else than before is known to be installed.
    var hasChanged: Bool {
        switch end {
        case .ended(.updated, _), .ended(.otherTarget, _): true
        case .ended(.unchanged, _), .ended(.failed, _), .ended(.unconfirmed, _), .notStarted: false
        }
    }
}
