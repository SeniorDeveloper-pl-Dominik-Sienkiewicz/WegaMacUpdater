import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Settling interrupted plugin updates")
struct AIToolsInterruptedOperationsTests {
    private let time = AIToolsPlanSamples.checkedAt
    private let formatter = AIToolsPlanSamples.identity("formatter@sample-tools")
    private let linter = AIToolsPlanSamples.identity("linter@sample-tools")

    private func facts(_ version: String) -> AIToolsInstalledFacts {
        AIToolsInstalledFacts(version: version, gitCommitSha: nil)
    }

    /// A journal as the next launch finds it, with one open operation for each key.
    private func journal(interrupted keys: [String], storage: FakeStorage = FakeStorage()) async throws -> AIToolsOperationJournal {
        let earlier = AIToolsOperationJournal(storage: storage)
        for key in keys { _ = try await earlier.start(AIToolsPlanSamples.plan(key: key), at: time) }
        return AIToolsOperationJournal(storage: storage)
    }

    private func recovery(_ journal: AIToolsOperationJournal, _ profile: FakeProfile) -> AIToolsInterruptedOperations {
        AIToolsInterruptedOperations(journal: journal, reader: profile, planning: profile, now: { [time] in time })
    }

    @Test func eachOperationIsSettledByWhatItsOwnPluginHasInstalledNow() async throws {
        let journal = try await journal(interrupted: ["formatter@sample-tools", "linter@sample-tools"])
        let profile = FakeProfile(plugins: [linter, formatter], installed: [formatter: facts("1.10.0"), linter: facts("1.9.0")])

        let settled = try await recovery(journal, profile).settle()

        #expect(settled.map(\.outcome) == [.updated, .unchanged])
        #expect(try await journal.operations().map(\.outcome) == [.updated, .unchanged])
        #expect(try await journal.interrupted().isEmpty)
        #expect(profile.steps == ["check", "installed formatter@sample-tools", "installed linter@sample-tools"])
    }

    @Test func aPluginThatIsNotFoundOrCannotBeReadIsUnconfirmed() async throws {
        let elsewhere = AIToolsPlanSamples.identity("formatter@another-catalog")
        let managed = AIToolsPlanSamples.identity("formatter@sample-tools", scope: .managed)
        let new = facts("1.10.0")
        let profiles = [
            FakeProfile(plugins: [elsewhere, managed], installed: [elsewhere: new, managed: new, formatter: new]),
            FakeProfile(outcome: .failed(.damagedData), installed: [formatter: new]),
            FakeProfile(outcome: .notFound, installed: [formatter: new]),
            FakeProfile(plugins: [formatter], installed: [:]),
            FakeProfile(plugins: [formatter], installed: [formatter: new], error: CocoaError(.fileReadCorruptFile)),
        ]
        for (index, profile) in profiles.enumerated() {
            let journal = try await journal(interrupted: ["formatter@sample-tools"])

            #expect(try await recovery(journal, profile).settle().map(\.outcome) == [.unconfirmed], "profile \(index)")
            #expect(try await journal.operations().map(\.outcome) == [.unconfirmed], "profile \(index)")
        }
    }

    @Test func nothingInterruptedMeansNothingIsRead() async throws {
        let profile = FakeProfile(plugins: [formatter], installed: [formatter: facts("1.10.0")])

        #expect(try await recovery(try await journal(interrupted: []), profile).settle().isEmpty)
        #expect(profile.steps.isEmpty)
    }

    @Test func aCancelledReadLeavesTheOperationForTheNextLaunch() async throws {
        let journal = try await journal(interrupted: ["formatter@sample-tools"])
        let profile = FakeProfile(plugins: [formatter], installed: [:], cancelsRead: true)
        let recovery = recovery(journal, profile)

        await #expect(throws: CancellationError.self) { try await Task { try await recovery.settle() }.value }
        #expect(try await journal.interrupted().count == 1)
    }

    @Test func anOutcomeThatCannotBeSavedStaysOpenAndIsNotReported() async throws {
        let storage = FakeStorage()
        let journal = try await journal(interrupted: ["formatter@sample-tools", "linter@sample-tools"], storage: storage)
        storage.refuseNextWrite()
        let profile = FakeProfile(plugins: [formatter, linter], installed: [formatter: facts("1.10.0"), linter: facts("1.10.0")])

        let settled = try await recovery(journal, profile).settle()

        #expect(settled.map(\.operation.item) == [AIToolsItem.plugin(linter, of: .claudeCode).key])
        #expect(try await journal.interrupted().map(\.item) == [AIToolsItem.plugin(formatter, of: .claudeCode).key])
    }
}

private final class FakeStorage: UpdateJournalStorage {
    private let state = Mutex<(data: Data?, refusesNext: Bool)>((nil, false))

    func refuseNextWrite() { state.withLock { $0.refusesNext = true } }
    func read() -> Data? { state.withLock { $0.data } }
    func write(_ data: Data) throws {
        try state.withLock {
            if $0.refusesNext {
                $0.refusesNext = false
                throw CocoaError(.fileWriteOutOfSpace)
            }
            $0.data = data
        }
    }
}

/// What is installed, with the order it was asked in. Asking it for a plan is written down too.
private final class FakeProfile: AIToolsReading, AIToolsUpdatePlanning {
    private let outcome: AIToolsCheckOutcome
    private let facts: [AIToolsPluginIdentity: AIToolsInstalledFacts]
    private let error: CocoaError?
    private let cancelsRead: Bool
    private let seen = Mutex<[String]>([])

    init(
        outcome: AIToolsCheckOutcome, installed: [AIToolsPluginIdentity: AIToolsInstalledFacts],
        error: CocoaError? = nil, cancelsRead: Bool = false
    ) {
        self.outcome = outcome
        facts = installed
        self.error = error
        self.cancelsRead = cancelsRead
    }

    convenience init(
        plugins: [AIToolsPluginIdentity], installed: [AIToolsPluginIdentity: AIToolsInstalledFacts],
        error: CocoaError? = nil, cancelsRead: Bool = false
    ) {
        let rows = plugins.map {
            AIToolsPlugin(
                id: .plugin($0), installedVersion: nil, installedRevision: nil, isEnabled: true, comparison: .equal,
                evidence: AIToolsEvidence(source: nil, offered: nil, catalogDate: nil, comparedBy: nil), contents: .unknown
            )
        }
        let result = AIToolsCheckResult(
            checkedAt: AIToolsPlanSamples.checkedAt, plugins: rows, catalogs: [], isCatalogListReadable: true,
            otherScopeCount: 0, otherScopesAreProjectsOnly: false
        )
        self.init(outcome: .result(result), installed: installed, error: error, cancelsRead: cancelsRead)
    }

    var steps: [String] { seen.withLock { $0 } }

    func check(commandFound: Bool, at time: Date) async throws -> AIToolsCheckOutcome {
        seen.withLock { $0.append("check") }
        return outcome
    }

    func plan(for plugin: AIToolsPluginIdentity) async throws -> AIToolsOperationPlan? {
        seen.withLock { $0.append("plan \(plugin.claudeKey)") }
        return nil
    }

    func installed(_ plugin: AIToolsPluginIdentity) async throws -> AIToolsInstalledFacts? {
        seen.withLock { $0.append("installed \(plugin.claudeKey)") }
        if cancelsRead { withUnsafeCurrentTask { $0?.cancel() } }
        if let error { throw error }
        return facts[plugin]
    }

    func facts(for plugin: AIToolsPluginIdentity) async -> AIToolsAdmissionFacts {
        preconditionFailure("settling admits nothing")
    }
}
