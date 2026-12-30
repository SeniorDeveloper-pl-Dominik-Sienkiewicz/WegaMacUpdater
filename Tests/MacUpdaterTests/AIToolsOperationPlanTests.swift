import Foundation
import MacUpdaterCore
import Testing

@Suite("Plan of one AI tool update")
struct AIToolsOperationPlanTests {
    private static let complete = AIToolsContentChanges(changes: [], isComplete: true)
    private static let offered = AIToolsEvidence(
        source: .pluginManifest, offered: .version("1.10.0"), catalogDate: AIToolsPlanSamples.checkedAt, comparedBy: .version
    )

    private static func plugin(
        _ id: AIToolsPluginID = .plugin(AIToolsPlanSamples.identity()),
        comparison: AIToolsComparison = .newer,
        evidence: AIToolsEvidence = offered
    ) -> AIToolsPlugin {
        AIToolsPlugin(
            id: id, installedVersion: "1.9.0", installedRevision: nil, isEnabled: true,
            comparison: comparison, evidence: evidence, contents: .unknown
        )
    }

    private static func catalog(_ name: String = "sample-tools") -> AIToolsCatalog {
        AIToolsCatalog(
            name: name, source: "github.com/sample/tools", kind: .git, copiedAt: AIToolsPlanSamples.checkedAt,
            autoUpdate: nil, isReadable: true, refreshBlock: nil, isCopyGitClone: true
        )
    }

    private static func result(_ plugins: [AIToolsPlugin]) -> AIToolsCheckResult {
        AIToolsCheckResult(
            checkedAt: AIToolsPlanSamples.checkedAt, plugins: plugins, catalogs: [catalog()],
            isCatalogListReadable: true, otherScopeCount: 0, otherScopesAreProjectsOnly: true
        )
    }

    // MARK: - one plugin

    @Test func planNamesWhatTheCheckFound() {
        let plan = AIToolsPlanner.operation(for: Self.plugin(), catalogs: [Self.catalog()], changes: Self.complete)
        #expect(plan == AIToolsPlanSamples.plan())
        #expect(plan?.canBeUndone == false)
    }

    @Test func onlyAFullIdentityWithACandidateToMoveToGetsAPlan() {
        let nothingOffered = AIToolsEvidence(source: nil, offered: nil, catalogDate: nil, comparedBy: nil)
        struct Row {
            let label: String
            let plugin: AIToolsPlugin
            var catalog = AIToolsOperationPlanTests.catalog()
            let isPlanned: Bool
        }
        let rows = [
            Row(label: "another revision", plugin: Self.plugin(comparison: .notComparable(.anotherRevision(coversWholeCatalog: false))), isPlanned: true),
            // Refusing an unknown install is the admission's rule, which needs a plan to name the reason.
            Row(label: "unknown install", plugin: Self.plugin(comparison: .noData(.installedVersionUnknown)), isPlanned: true),
            Row(label: "no full identity", plugin: Self.plugin(.incomplete(text: "formatter", position: 0)), isPlanned: false),
            Row(label: "the same version", plugin: Self.plugin(comparison: .equal), isPlanned: false),
            Row(label: "an older catalog", plugin: Self.plugin(comparison: .older), isPlanned: false),
            Row(label: "no candidate", plugin: Self.plugin(comparison: .noData(.catalogStatesNothing), evidence: nothingOffered), isPlanned: false),
            Row(label: "an unknown catalog", plugin: Self.plugin(), catalog: Self.catalog("other"), isPlanned: false),
        ]
        for row in rows {
            let plan = AIToolsPlanner.operation(for: row.plugin, catalogs: [row.catalog], changes: Self.complete)
            #expect((plan != nil) == row.isPlanned, "\(row.label)")
        }
    }

    // MARK: - a fresh read

    @Test func anyDifferenceInAFreshReadBlocksTheOldPlan() {
        let plan = AIToolsPlanSamples.plan(installedRevision: "a1b2c3d4e5f6")
        func fresh(
            key: String = "formatter@sample-tools", scope: AIToolsScope = .user, address: String? = "github.com/sample/tools",
            version: String? = "1.9.0", revision: String? = "a1b2c3d4e5f6", candidate: AIToolsFact = .version("1.10.0"),
            changes: AIToolsContentChanges = Self.complete
        ) -> AIToolsOperationPlan {
            AIToolsPlanSamples.plan(
                key: key, scope: scope, source: AIToolsCatalogSource(kind: .git, address: address),
                installedVersion: version, installedRevision: revision, candidate: candidate, changes: changes
            )
        }
        let rows: [(fresh: AIToolsOperationPlan?, differences: [AIToolsPlanDifference])] = [
            (fresh(), []),
            (nil, [.nothingToPlan]),
            (fresh(key: "other@sample-tools"), [.plugin]),
            (fresh(scope: .managed), [.scope]),
            (fresh(address: "github.com/other/tools"), [.source]),
            (fresh(address: nil), [.source]),
            (fresh(version: "1.9.1"), [.installed]),
            (fresh(revision: "0f9e8d7c6b5a"), [.installed]),
            (fresh(revision: nil), [.installed]),
            (fresh(candidate: .version("1.11.0")), [.candidate]),
            (fresh(changes: .unverified), [.changes]),
            (fresh(version: "1.10.0", candidate: .version("1.11.0")), [.installed, .candidate]),
        ]
        for row in rows {
            #expect(plan.differences(from: row.fresh) == row.differences, "\(row.differences)")
        }
    }

    // MARK: - several plugins

    @Test func emptySelectionPlansNothing() {
        let batch = AIToolsPlanner.batch(for: [], in: Self.result([Self.plugin()]), changes: [:])
        #expect(batch.operations.isEmpty)
        #expect(batch.leftOut.isEmpty)
    }

    @Test func batchKeepsOnlyFullyComparedPluginsAndNamesTheRest() {
        let keys = ["one@sample-tools", "two@sample-tools", "three@sample-tools", "four@sample-tools"]
        let identities = keys.map { AIToolsPlanSamples.identity($0) }
        let gone = AIToolsPluginID.plugin(AIToolsPlanSamples.identity("gone@sample-tools"))
        let hook = AIToolsContentChange(part: .hook, kind: .added, name: "Stop")
        let batch = AIToolsPlanner.batch(
            for: Set(identities.dropLast().map(AIToolsPluginID.plugin) + [gone]),
            in: Self.result(identities.map { Self.plugin(.plugin($0)) }),
            changes: [
                identities[0]: Self.complete,
                identities[1]: AIToolsContentChanges(changes: [hook], isComplete: false),
                identities[3]: Self.complete,
            ]
        )
        #expect(batch.operations.map(\.identity) == [identities[0]])
        #expect(batch.leftOut == [.plugin(identities[1]), .plugin(identities[2]), gone])
    }
}
