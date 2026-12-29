/// Whether what an item has installed still agrees with its saved rule.
public enum AIToolsRuleStanding: Equatable, Sendable {
    /// Nothing contradicts the rule, or there is none.
    case kept
    /// The install holds `installed`, which the rule was to keep away. Wega offers no such
    /// update, so the change was made outside it.
    case broken(installed: AIToolsFact)
    /// What is installed cannot be set against the rule.
    case notEstablished
}

/// The saved rules of AI items. A `pinned` rule is an upper limit, or holds exactly its version
/// when it says so. A revision or a digest has no order, so either kind of pin allows only itself.
public enum AIToolsItemRules {
    /// Whether the update to `offered` stays hidden. A pin hides what it cannot judge; a skip shows it.
    public static func hides(
        _ item: AIToolsItem,
        offering offered: AIToolsFact?,
        rules: [String: UpdatePolicyEntry]
    ) -> Bool {
        guard let rule = rules[item.key] else { return false }
        switch rule.policy {
        case .ignored:
            return true
        case .skipped(let skipped):
            return offered.map { isSame($0, as: skipped) } ?? false
        case .pinned(let pinned):
            guard let offered else { return true }
            if rule.holdsExactVersion == true { return !isSame(offered, as: pinned) }
            let order = order(of: offered, after: pinned)
            return order != .equal && order != .older
        }
    }

    public static func standing(
        of item: AIToolsItem,
        installed: AIToolsInstalledFacts,
        rules: [String: UpdatePolicyEntry]
    ) -> AIToolsRuleStanding {
        guard let rule = rules[item.key] else { return .kept }
        let target: String
        switch rule.policy {
        case .ignored: return .kept
        case .skipped(let version), .pinned(let version): target = version
        }
        let actual: AIToolsFact? = if case .revision = AIToolsFact.reading(target) {
            installed.revision.map(AIToolsFact.revision)
        } else {
            installed.version.map(AIToolsFact.version)
        }
        guard let actual else { return .notEstablished }

        let isTarget = isSame(actual, as: target)
        if case .skipped = rule.policy { return isTarget ? .broken(installed: actual) : .kept }
        if isTarget { return .kept }
        if rule.holdsExactVersion == true || isRevision(actual) { return .broken(installed: actual) }
        switch order(of: actual, after: target) {
        case .newer: return .broken(installed: actual)
        case .equal, .older: return .kept
        case .notComparable, .noData: return .notEstablished
        }
    }

    private static func isRevision(_ fact: AIToolsFact) -> Bool {
        if case .revision = fact { true } else { false }
    }

    /// The same identifier: a revision also by its short form, a version or a digest by its text.
    private static func isSame(_ fact: AIToolsFact, as saved: String) -> Bool {
        switch fact {
        case .version(let version): version == saved
        case .revision(let revision): AIToolsRevision.same(revision, saved)
        }
    }

    /// Where `fact` stands against `limit`, by the same order a check of plugins uses.
    private static func order(of fact: AIToolsFact, after limit: String) -> AIToolsComparison {
        AIToolsComparator.compare(
            [AIToolsInstalledFacts(version: limit, gitCommitSha: nil)],
            with: .offers(fact, from: .pluginManifest),
            catalogDate: nil
        ).comparison
    }
}
