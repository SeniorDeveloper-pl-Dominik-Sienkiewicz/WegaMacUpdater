import MacUpdaterCore

/// The user's saved rules, applied to the plugins of Claude Code.
extension AIToolsPlugin {
    /// Whether a rule hides the newer version. The plugin itself stays in the list.
    func isUpdateHidden(by rules: [String: UpdatePolicyEntry]) -> Bool {
        guard case .plugin(let identity) = id else { return false }
        return AIToolsItemRules.hides(.plugin(identity, of: .claudeCode), offering: evidence.offered, rules: rules)
    }

    func isNewer(after rules: [String: UpdatePolicyEntry]) -> Bool {
        isNewer && !isUpdateHidden(by: rules)
    }
}

extension AIToolsStore {
    /// The number for the sidebar, without what a rule hides.
    func newerCount(after rules: [String: UpdatePolicyEntry]) -> Int {
        age == .current ? result?.plugins.count { $0.isNewer(after: rules) } ?? 0 : 0
    }
}
