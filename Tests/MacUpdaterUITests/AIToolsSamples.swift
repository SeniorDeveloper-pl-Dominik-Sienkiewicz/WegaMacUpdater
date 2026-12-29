import Foundation
import MacUpdaterCore

/// Plugins, catalogs and check results for the tests of the app target. Every value has a default.
enum AIToolsSamples {
    /// 29 December 2026, 10:14 UTC.
    static let checkedAt = Date(timeIntervalSince1970: 1_798_539_240)
    /// 11 December 2026, 00:00 UTC.
    static let catalogDate = Date(timeIntervalSince1970: 1_796_947_200)

    static func evidence(
        source: AIToolsEvidenceSource? = .pluginManifest,
        offered: AIToolsFact? = .version("1.9.0"),
        catalogDate: Date? = AIToolsSamples.catalogDate,
        comparedBy: AIToolsComparedBy? = .version
    ) -> AIToolsEvidence {
        AIToolsEvidence(source: source, offered: offered, catalogDate: catalogDate, comparedBy: comparedBy)
    }

    /// `id`, when given, replaces the identity made of `name`, `catalog` and `scope`.
    static func plugin(
        name: String = "formatter",
        catalog: String = "sample-tools",
        scope: AIToolsScope = .user,
        id: AIToolsPluginID? = nil,
        installedVersion: String? = "1.9.0",
        installedRevision: String? = nil,
        isEnabled: Bool? = true,
        comparison: AIToolsComparison = .equal,
        evidence: AIToolsEvidence = AIToolsSamples.evidence(),
        contents: AIToolsContents = AIToolsContents(skills: 2, agents: 1, hooks: 0)
    ) -> AIToolsPlugin {
        AIToolsPlugin(
            id: id ?? identity(name: name, catalog: catalog, scope: scope),
            installedVersion: installedVersion,
            installedRevision: installedRevision,
            isEnabled: isEnabled,
            comparison: comparison,
            evidence: evidence,
            contents: contents
        )
    }

    static func catalog(
        name: String = "sample-tools",
        source: String? = "github.com/example/sample-tools",
        kind: AIToolsCatalogKind = .git,
        copiedAt: Date? = AIToolsSamples.catalogDate,
        autoUpdate: Bool? = true,
        isReadable: Bool = true,
        refreshBlock: AIToolsRefreshBlock? = nil,
        isCopyGitClone: Bool = true
    ) -> AIToolsCatalog {
        AIToolsCatalog(
            name: name,
            source: source,
            kind: kind,
            copiedAt: copiedAt,
            autoUpdate: autoUpdate,
            isReadable: isReadable,
            refreshBlock: refreshBlock,
            isCopyGitClone: isCopyGitClone
        )
    }

    static func result(
        checkedAt: Date = AIToolsSamples.checkedAt,
        plugins: [AIToolsPlugin] = [AIToolsSamples.plugin()],
        catalogs: [AIToolsCatalog] = [AIToolsSamples.catalog()],
        isCatalogListReadable: Bool = true,
        otherScopeCount: Int = 0,
        otherScopesAreProjectsOnly: Bool = true
    ) -> AIToolsCheckResult {
        AIToolsCheckResult(
            checkedAt: checkedAt,
            plugins: plugins,
            catalogs: catalogs,
            isCatalogListReadable: isCatalogListReadable,
            otherScopeCount: otherScopeCount,
            otherScopesAreProjectsOnly: otherScopesAreProjectsOnly
        )
    }

    /// A name and catalog that make no identity give an incomplete entry, as the reader would.
    private static func identity(name: String, catalog: String, scope: AIToolsScope) -> AIToolsPluginID {
        let key = "\(name)@\(catalog)"
        guard let identity = AIToolsPluginIdentity(key: key, scope: scope) else {
            return .incomplete(text: key, position: 0)
        }
        return .plugin(identity)
    }
}
