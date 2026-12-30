import Foundation
import MacUpdaterCore
import Synchronization
@testable import WegaMacUpdater

/// Invented plans for the tests of the update screen. Each argument changes one thing of the same plan.
enum AIToolsUpdateSamples {
    static func identity(_ name: String, scope: AIToolsScope = .user) -> AIToolsPluginIdentity {
        guard let identity = AIToolsPluginIdentity(key: "\(name)@sample-tools", scope: scope) else {
            preconditionFailure("\(name) is not a plugin name")
        }
        return identity
    }

    static func plan(
        _ name: String = "formatter",
        installedVersion: String? = "1.9.0",
        installedRevision: String? = nil,
        candidate: AIToolsFact = .version("1.10.0"),
        changes: [AIToolsContentChange] = [],
        isComplete: Bool = true
    ) -> AIToolsOperationPlan {
        AIToolsOperationPlan(
            identity: identity(name),
            source: AIToolsCatalogSource(kind: .git, address: "github.com/example/sample-tools"),
            installed: AIToolsInstalledFacts(version: installedVersion, gitCommitSha: installedRevision),
            candidate: candidate,
            evidence: AIToolsSamples.evidence(offered: candidate),
            method: .claudeCode,
            changes: AIToolsContentChanges(changes: changes, isComplete: isComplete)
        )
    }

    static let newHook = AIToolsContentChange(part: .hook, kind: .added, name: "PostToolUse")
}

struct FakeAIToolsPlanning: AIToolsUpdatePlanning {
    struct Unreadable: Error {}

    /// A plugin without an entry has nothing to update.
    var plans: [AIToolsPluginIdentity: AIToolsOperationPlan] = [:]
    var unreadable: Set<AIToolsPluginIdentity> = []
    /// Nobody can tell whether the files of these were edited.
    var uncheckedEdits: Set<AIToolsPluginIdentity> = []

    func plan(for plugin: AIToolsPluginIdentity) async throws -> AIToolsOperationPlan? {
        if unreadable.contains(plugin) { throw Unreadable() }
        return plans[plugin]
    }

    func installed(_ plugin: AIToolsPluginIdentity) async throws -> AIToolsInstalledFacts? { nil }

    func facts(for plugin: AIToolsPluginIdentity) async -> AIToolsAdmissionFacts {
        AIToolsAdmissionFacts(hasSourceConflict: false, hasLocalChanges: uncheckedEdits.contains(plugin) ? nil : false, vendorDemands: [])
    }
}

/// Notes what it was asked to run and answers as `answer` says, by default that all is updated.
final class FakeAIToolsUpdateQueue: AIToolsUpdateQueueing {
    typealias Progress = @Sendable ([AIToolsQueueItem]) -> Void

    struct Call: Equatable {
        let plans: [AIToolsOperationPlan]
        let consents: [AIToolsUpdateConsent]
    }

    private let noted = Mutex<[Call]>([])
    private let answer: @Sendable ([AIToolsOperationPlan], Progress) async -> [AIToolsQueueItem]

    init(answer: @escaping @Sendable ([AIToolsOperationPlan], Progress) async -> [AIToolsQueueItem] = { plans, _ in
        plans.map { AIToolsQueueItem(plan: $0, state: .ended(.ended(.updated, command: .done))) }
    }) {
        self.answer = answer
    }

    var calls: [Call] { noted.withLock { $0 } }

    func run(
        _ plans: [AIToolsOperationPlan], consents: [AIToolsUpdateConsent], progress: @escaping Progress
    ) async -> [AIToolsQueueItem] {
        noted.withLock { $0.append(Call(plans: plans, consents: consents)) }
        return await answer(plans, progress)
    }
}
