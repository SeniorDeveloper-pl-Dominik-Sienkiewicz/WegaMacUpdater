import Foundation
import MacUpdaterCore
import Synchronization
@testable import WegaMacUpdater

/// Invented changes. Each argument changes one thing of the same plan.
enum AIToolsChangeSamples {
    static let skill = AIToolsItem.skill(name: "reviewer", agent: nil)
    static let tool = AIToolsItem.uvTool(name: "sample-server")
    static let model = AIToolsItem.model(name: "sample:7b")
    static let material = AIToolsRecoveryMaterial(folder: "/marker/reviewer", lockFile: "/marker/lock", lockKey: "reviewer")
    static let old = String(repeating: "a", count: 40), new = String(repeating: "b", count: 40)

    static func plan(
        _ item: AIToolsItem = skill, undoes: UUID? = nil, method: AIToolsChangeMethod = .skillsCLI,
        installed: AIToolsChangeState = .init(revision: old), candidate: AIToolsChangeState? = .init(revision: new),
        consents: Set<AIToolsChangeConsent> = [], recovery: AIToolsRecoveryMaterial? = nil
    ) -> AIToolsChangePlan {
        AIToolsChangePlan(target: undoes.map(AIToolsChangeTarget.undo) ?? .update(item), item: item, method: method,
                          installed: installed, candidate: candidate, consents: consents, recovery: recovery)
    }

    static func download(candidate: AIToolsChangeState? = nil) -> AIToolsChangePlan {
        plan(model, method: .ollama, candidate: candidate, consents: Set(AIToolsChangeConsent.allCases))
    }

    static func request(_ plan: AIToolsChangePlan, on source: AIToolsSource = .skills) -> AIToolsChangePreview.Request {
        .init(target: plan.target, item: plan.item, source: source)
    }
}

/// Changes nothing. `change` is what stands for the change; it is asked only when a change may begin.
final class FakeAIToolsChangeProvider: AIToolsChangeProviding {
    typealias Progress = @Sendable (AIToolsTransferProgress) -> Void

    let plan: AIToolsChangePlan
    private let change: @Sendable (Progress) async -> AIToolsChangeCommandEnd
    private let noted = Mutex(0)

    init(_ plan: AIToolsChangePlan, change: @escaping @Sendable (Progress) async -> AIToolsChangeCommandEnd = { _ in .done }) {
        self.plan = plan
        self.change = change
    }

    var changes: Int { noted.withLock { $0 } }

    func finding(for target: AIToolsChangeTarget) async throws -> AIToolsChangeFinding { .ready(plan) }

    func perform(_ plan: AIToolsChangePlan, operation: UUID, progress: @escaping Progress) async -> AIToolsChangeCommandEnd {
        noted.withLock { $0 += 1 }
        return await change(progress)
    }

    func state(after plan: AIToolsChangePlan) async throws -> AIToolsChangeState? { plan.candidate }
    func state(of item: AIToolsItem) async throws -> AIToolsChangeState? { nil }
}

struct FakeAIToolsRecoveryCopies: AIToolsRecoveryCopying {
    func makeCopy(of material: AIToolsRecoveryMaterial, for operation: UUID) async throws(AIToolsChangeBlock) {}
    func rememberResult(of material: AIToolsRecoveryMaterial, for operation: UUID, verified: AIToolsChangeState?) async {}
}

final class MemoryUpdateJournalStorage: UpdateJournalStorage {
    private let saved = Mutex<Data?>(nil)

    func read() -> Data? { saved.withLock { $0 } }
    func write(_ data: Data) throws { saved.withLock { $0 = data } }
}
