import Foundation
import MacUpdaterCore

/// Plans for the tests of whatever consumes one. Each argument changes one thing of the same plan.
enum AIToolsPlanSamples {
    static let checkedAt = Date(timeIntervalSince1970: 1_796_947_200)

    static func identity(
        _ key: String = "formatter@sample-tools",
        scope: AIToolsScope = .user
    ) -> AIToolsPluginIdentity {
        guard let identity = AIToolsPluginIdentity(key: key, scope: scope) else {
            preconditionFailure("\(key) is not a plugin key")
        }
        return identity
    }

    static func plan(
        key: String = "formatter@sample-tools",
        scope: AIToolsScope = .user,
        source: AIToolsCatalogSource = AIToolsCatalogSource(kind: .git, address: "github.com/sample/tools"),
        installedVersion: String? = "1.9.0",
        installedRevision: String? = nil,
        candidate: AIToolsFact = .version("1.10.0"),
        changes: AIToolsContentChanges = AIToolsContentChanges(changes: [], isComplete: true)
    ) -> AIToolsOperationPlan {
        AIToolsOperationPlan(
            identity: identity(key, scope: scope),
            source: source,
            installed: AIToolsInstalledFacts(version: installedVersion, gitCommitSha: installedRevision),
            candidate: candidate,
            evidence: AIToolsEvidence(
                source: .pluginManifest, offered: candidate, catalogDate: checkedAt, comparedBy: .version
            ),
            method: .claudeCode,
            changes: changes
        )
    }
}
