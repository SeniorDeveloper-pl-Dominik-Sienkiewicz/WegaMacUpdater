import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Changes of skills, uv tools and models")
struct AIToolsChangeExecutorTests {
    private let time = AIToolsPlanSamples.checkedAt
    private let old = AIToolsChangeState(revision: String(repeating: "a", count: 40))
    private let new = AIToolsChangeState(revision: String(repeating: "b", count: 40))
    private let other = AIToolsChangeState(revision: String(repeating: "c", count: 40))
    private let item = AIToolsItem.skill(name: "notes", agent: nil)
    private let material = AIToolsRecoveryMaterial(folder: "/tmp/notes", lockFile: "/tmp/lock", lockKey: "notes")

    private func plan(
        _ target: AIToolsChangeTarget? = nil, candidate: AIToolsChangeState?? = nil,
        consents: Set<AIToolsChangeConsent> = [], recovery: AIToolsRecoveryMaterial? = nil, evidence: [String] = []
    ) -> AIToolsChangePlan {
        AIToolsChangePlan(
            target: target ?? .update(item), item: item, method: .skillsCLI, installed: old,
            candidate: candidate ?? new, consents: consents, recovery: recovery, evidence: evidence
        )
    }

    private func executor(_ bench: Bench, _ journal: AIToolsOperationJournal) -> AIToolsChangeExecutor {
        AIToolsChangeExecutor(provider: { _ in bench }, copies: bench, journal: journal, now: { [time] in time })
    }

    private func run(
        _ plan: AIToolsChangePlan, _ bench: Bench, consents: Set<AIToolsChangeConsent> = [],
        journal: AIToolsOperationJournal = .init(storage: MemoryStorage())
    ) async -> AIToolsChangeEnd {
        await executor(bench, journal).run(plan, consents: consents) { _ in }
    }

    // MARK: - Before the change

    @Test func aPlanThatAFreshReadNoLongerGivesDoesNotStart() async throws {
        let shown = plan()
        let findings: [(AIToolsChangeFinding, AIToolsChangeHalt)] = [
            (.ready(plan(evidence: ["another neighbour"])), .changed),
            (.ready(plan(candidate: .some(other))), .changed),
            (.nothingToUpdate, .changed),
            (.blocked(.localChanges), .blocked(.localChanges)),
        ]
        for (finding, halt) in findings {
            let bench = Bench(finding)
            let journal = AIToolsOperationJournal(storage: MemoryStorage())
            #expect(await run(shown, bench, journal: journal) == .notStarted(halt))
            #expect(bench.steps == ["finding"])
            #expect(try await journal.operations().isEmpty)
        }
    }

    @Test func everyConsentThePlanAsksForIsNeeded() async {
        let asking = plan(consents: [.uncheckedContent, .unknownTransferSize])
        let bench = Bench(.ready(asking), after: new)
        #expect(await run(asking, bench, consents: [.uncheckedContent]) == .notStarted(.needsConsent))
        #expect(bench.steps.isEmpty)
        #expect(await run(asking, bench, consents: [.uncheckedContent, .unknownTransferSize]) == .ended(.updated, command: .done))
    }

    @Test func aStartThatCannotBeSavedChangesNothing() async {
        let bench = Bench(.ready(plan()))
        let storage = MemoryStorage()
        storage.refusesWrites = true
        #expect(await run(plan(), bench, journal: .init(storage: storage)) == .notStarted(.startNotSaved))
        #expect(bench.steps == ["finding"])
    }

    @Test func aChangeWhoseEarlierOneHasNoKnownEndSaysSo() async throws {
        let storage = MemoryStorage()
        _ = try await AIToolsOperationJournal(storage: storage).start(plan(), at: time)
        let bench = Bench(.ready(plan()))
        #expect(await run(plan(), bench, journal: .init(storage: storage)) == .notStarted(.earlierChangeOpen))
        #expect(bench.steps == ["finding"])
    }

    @Test func theCopyIsMadeBeforeTheChangeAndItsFailureStopsIt() async throws {
        let shown = plan(recovery: material)
        let journal = AIToolsOperationJournal(storage: MemoryStorage())
        let bench = Bench(.ready(shown), after: new)
        #expect(await run(shown, bench, journal: journal) == .ended(.updated, command: .done))
        #expect(bench.steps == ["finding", "copy", "perform", "state", "result"])

        let unproved = Bench(.ready(shown), after: nil)
        _ = await run(shown, unproved, journal: journal)
        #expect(unproved.steps == ["finding", "copy", "perform", "state"])

        let full = Bench(.ready(shown), copyFailure: .noSpaceForCopy)
        #expect(await run(shown, full, journal: journal) == .notStarted(.blocked(.noSpaceForCopy)))
        #expect(full.steps == ["finding", "copy"])
        let last = try #require(try await journal.operations().last)
        #expect(last.outcome == .unchanged)
        #expect(last.phase == .planned)
    }

    @Test func runningIsSavedBeforeTheChangeBegins() async throws {
        let storage = MemoryStorage()
        let bench = Bench(.ready(plan()), after: new)
        bench.onPerform = {
            let seen = try? await AIToolsOperationJournal(storage: storage).operations().first
            #expect(seen?.phase == .running)
            #expect(seen?.outcome == nil)
        }
        _ = await run(plan(), bench, journal: .init(storage: storage))
        #expect(bench.steps.contains("perform"))
    }

    // MARK: - The outcome

    @Test func onlyAReadAfterTheChangeDecidesTheOutcome() async throws {
        struct Case {
            let state: AIToolsChangeState?
            let command: AIToolsChangeCommandEnd
            let outcome: AIToolsOperationOutcome
        }
        let cases = [
            Case(state: new, command: .failed, outcome: .updated),
            Case(state: old, command: .done, outcome: .unchanged),
            Case(state: old, command: .failed, outcome: .failed),
            Case(state: other, command: .done, outcome: .otherTarget),
            Case(state: nil, command: .done, outcome: .unconfirmed),
            Case(state: new, command: .connectionLost, outcome: .updated),
            Case(state: old, command: .connectionLost, outcome: .unchanged),
            Case(state: nil, command: .couldNotStart, outcome: .failed),
        ]
        for each in cases {
            let (state, command, outcome) = (each.state, each.command, each.outcome)
            let journal = AIToolsOperationJournal(storage: MemoryStorage())
            let bench = Bench(.ready(plan()), command: command, after: state)
            #expect(await run(plan(), bench, journal: journal) == .ended(outcome, command: command))
            #expect(try await journal.operations().first?.outcome == outcome)
        }
    }

    @Test func withoutAKnownCandidateAnyOtherStateIsTheUpdate() async {
        let open = plan(candidate: .some(nil))
        #expect(await run(open, Bench(.ready(open), after: other)) == .ended(.updated, command: .done))
        #expect(await run(open, Bench(.ready(open), after: old)) == .ended(.unchanged, command: .done))
        #expect(await run(open, Bench(.ready(open), after: nil)) == .ended(.unconfirmed, command: .done))
    }

    @Test func aStoppedChangeIsStillReadAndRecorded() async throws {
        let journal = AIToolsOperationJournal(storage: MemoryStorage())
        let bench = Bench(.ready(plan()), command: .stopped, after: old)
        bench.onPerform = { withUnsafeCurrentTask { $0?.cancel() } }
        let end = await Task { await run(plan(), bench, journal: journal) }.value
        #expect(end == .ended(.unchanged, command: .stopped))
        #expect(try await journal.operations().first?.outcome == .unchanged)
    }

    @Test func onlyOneChangeRunsAtATime() async {
        let bench = Bench(.ready(plan()), after: new)
        let executor = executor(bench, .init(storage: MemoryStorage()))
        let shown = plan()
        bench.onPerform = {
            #expect(await executor.run(shown, consents: []) { _ in } == .notStarted(.alreadyRunning))
        }
        #expect(await executor.run(shown, consents: []) { _ in } == .ended(.updated, command: .done))
    }

    // MARK: - Taking back

    @Test func aConfirmedUndoMarksTheChangeItTookBackAndAFailedOneDoesNot() async throws {
        for (state, phase) in [(new, AIToolsOperationPhase.undone), (nil, .verifying)] {
            let journal = AIToolsOperationJournal(storage: MemoryStorage())
            _ = await run(plan(), Bench(.ready(plan()), after: new), journal: journal)
            let first = try #require(try await journal.operations().first?.id)
            let undo = plan(.undo(first))
            _ = await run(undo, Bench(.ready(undo), after: state), journal: journal)
            let saved = try await journal.operations()
            #expect(saved.map(\.undoes) == [nil, first])
            #expect(saved.first?.phase == phase)
        }
    }

    // MARK: - After a restart

    @Test func aRestartSettlesByReadingAndNeverChangesAnything() async throws {
        let storage = MemoryStorage()
        let earlier = AIToolsOperationJournal(storage: storage)
        let first = try await earlier.start(plan(), at: time)
        try await earlier.finish(first, as: .updated, at: time)
        _ = try await earlier.start(plan(.undo(first)), at: time)

        let journal = AIToolsOperationJournal(storage: storage)
        let bench = Bench(.nothingToUpdate, after: new)
        try await AIToolsInterruptedChanges(journal: journal, provider: { _ in bench }, now: { [time] in time }).settle()

        #expect(bench.steps == ["state of \(item.key)"])
        let saved = try await journal.operations()
        #expect(saved.map(\.outcome) == [.updated, .updated])
        #expect(saved.first?.phase == .undone)
    }

    @Test func anItemThatCannotBeReadAfterARestartIsUnconfirmed() async throws {
        let storage = MemoryStorage()
        _ = try await AIToolsOperationJournal(storage: storage).start(plan(), at: time)
        let journal = AIToolsOperationJournal(storage: storage)
        try await AIToolsInterruptedChanges(journal: journal, provider: { _ in nil }, now: { [time] in time }).settle()
        #expect(try await journal.operations().map(\.outcome) == [.unconfirmed])
    }

    // MARK: - What is saved

    @Test func aTextThatCouldHoldAPathOrAnAddressIsNeverSaved() async throws {
        #expect(AIToolsChangeState(version: "/Users/someone", revision: "https://host") == AIToolsChangeState())
        let digest = String(repeating: "0a", count: 32)
        #expect(AIToolsChangeState(revision: digest.uppercased()).revision == digest)

        let journal = AIToolsOperationJournal(storage: MemoryStorage())
        for item in [AIToolsItem.skill(name: "../x", agent: nil), .model(name: "http://host/x"), .uvTool(name: "a b"), .agentCLI(.codex)] {
            let plan = AIToolsChangePlan(target: .update(item), item: item, method: .uv, installed: old, candidate: nil)
            await #expect(throws: AIToolsOperationJournalError.itemNotAccepted) { try await journal.start(plan, at: time) }
        }
    }
}

private final class MemoryStorage: UpdateJournalStorage {
    private struct Refusal: Error {}
    private let state = Mutex<(data: Data?, refuses: Bool)>((nil, false))
    var refusesWrites: Bool {
        get { state.withLock { $0.refuses } }
        set { state.withLock { $0.refuses = newValue } }
    }

    func read() -> Data? { state.withLock { $0.data } }
    func write(_ data: Data) throws {
        try state.withLock {
            if $0.refuses { throw Refusal() }
            $0.data = data
        }
    }
}

private final class Bench: AIToolsChangeProviding, AIToolsRecoveryCopying {
    private let answer: AIToolsChangeFinding
    private let copyFailure: AIToolsChangeBlock?
    private let command: AIToolsChangeCommandEnd
    private let after: AIToolsChangeState?
    private let log = Mutex<[String]>([])
    private let hook = Mutex<(@Sendable () async -> Void)?>(nil)

    init(
        _ answer: AIToolsChangeFinding, copyFailure: AIToolsChangeBlock? = nil,
        command: AIToolsChangeCommandEnd = .done, after: AIToolsChangeState? = nil
    ) {
        self.answer = answer
        self.copyFailure = copyFailure
        self.command = command
        self.after = after
    }

    var steps: [String] { log.withLock { $0 } }
    var onPerform: (@Sendable () async -> Void)? {
        get { hook.withLock { $0 } }
        set { hook.withLock { $0 = newValue } }
    }

    func finding(for target: AIToolsChangeTarget) -> AIToolsChangeFinding {
        log.withLock { $0.append("finding") }
        return answer
    }

    func makeCopy(of material: AIToolsRecoveryMaterial, for operation: UUID) async throws(AIToolsChangeBlock) {
        log.withLock { $0.append("copy") }
        if let copyFailure { throw copyFailure }
    }

    func rememberResult(of material: AIToolsRecoveryMaterial, for operation: UUID) {
        log.withLock { $0.append("result") }
    }

    func perform(
        _ plan: AIToolsChangePlan, operation: UUID, progress: @escaping @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd {
        log.withLock { $0.append("perform") }
        await onPerform?()
        return command
    }

    func state(after plan: AIToolsChangePlan) -> AIToolsChangeState? {
        log.withLock { $0.append("state") }
        return after
    }

    func state(of item: AIToolsItem) -> AIToolsChangeState? {
        log.withLock { $0.append("state of \(item.key)") }
        return after
    }
}
