/// The operations a selection of several plugins leads to.
public struct AIToolsBatchPlan: Equatable, Sendable {
    public let operations: [AIToolsOperationPlan]
    /// What was selected and gets no operation here.
    public let leftOut: Set<AIToolsPluginID>
}

public enum AIToolsPlanner {
    /// The update of one plugin; `nil` without a full identity, a known catalog or a candidate, and
    /// when the catalog offers the installed version or an older one.
    public static func operation(
        for plugin: AIToolsPlugin,
        catalogs: [AIToolsCatalog],
        changes: AIToolsContentChanges
    ) -> AIToolsOperationPlan? {
        guard let identity = plugin.identity,
              plugin.comparison != .equal, plugin.comparison != .older,
              let candidate = plugin.evidence.offered,
              let catalog = catalogs.first(where: { $0.name == identity.catalog }) else { return nil }
        return AIToolsOperationPlan(
            identity: identity,
            source: AIToolsCatalogSource(kind: catalog.kind, address: catalog.source),
            installed: AIToolsInstalledFacts(version: plugin.installedVersion, gitCommitSha: plugin.installedRevision),
            candidate: candidate,
            evidence: plugin.evidence,
            method: .claudeCode,
            changes: changes
        )
    }

    /// An empty selection plans nothing. A plugin without an entry in `changes` was not compared.
    public static func batch(
        for selection: Set<AIToolsPluginID>,
        in result: AIToolsCheckResult,
        changes: [AIToolsPluginIdentity: AIToolsContentChanges]
    ) -> AIToolsBatchPlan {
        let operations = result.plugins.filter { selection.contains($0.id) }.compactMap { plugin in
            operation(for: plugin, catalogs: result.catalogs, changes: plugin.identity.flatMap { changes[$0] } ?? .unverified)
        }.filter(\.isAllowedInBatch)
        return AIToolsBatchPlan(
            operations: operations,
            leftOut: selection.subtracting(operations.map { .plugin($0.identity) })
        )
    }
}

private extension AIToolsPlugin {
    var identity: AIToolsPluginIdentity? {
        if case .plugin(let identity) = id { identity } else { nil }
    }
}
