import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Running approved plugin updates one after another")
struct AIToolsUpdateQueueTests {
    private static let updated = AIToolsExecutionEnd.ended(.updated, command: .done)

    private let first = AIToolsPlanSamples.plan(key: "first@tools")
    private let second = AIToolsPlanSamples.plan(key: "second@tools")
    private let third = AIToolsPlanSamples.plan(key: "third@tools")
    private let elsewhere = AIToolsPlanSamples.plan(key: "other@elsewhere")
    private let unverified = AIToolsPlanSamples.plan(
        key: "unverified@tools", changes: AIToolsContentChanges(changes: [], isComplete: false)
    )

    // MARK: One after another

    @Test func progressListsEveryItemInOrderAfterEachChange() async {
        let bench = Bench()

        let items = await bench.run([first, elsewhere])

        #expect(items == [.init(plan: first, state: .ended(Self.updated)), .init(plan: elsewhere, state: .ended(Self.updated))])
        #expect(bench.reports.map { $0.map(\.plan) } == Array(repeating: [first, elsewhere], count: 5))
        #expect(bench.reports.map { $0.map(\.state) } == [
            [.waiting, .waiting],
            [.running, .waiting],
            [.ended(Self.updated), .waiting],
            [.ended(Self.updated), .running],
            [.ended(Self.updated), .ended(Self.updated)],
        ])
    }

    @Test func noPlansMeanNoOperation() async {
        let bench = Bench()

        #expect(await bench.run([]).isEmpty)
        #expect(bench.executed.isEmpty && bench.reports.isEmpty)
    }

    @Test func eachPlanGetsOnlyTheConsentGivenForIt() async {
        let bench = Bench()

        _ = await bench.run([first, second], consents: [AIToolsUpdateConsent(points: [.hooks], plan: second)])

        #expect(bench.consents == [nil, AIToolsUpdateConsent(points: [.hooks], plan: second)])
    }

    // MARK: After an error

    @Test func aFailedSecondItemKeepsTheFirstResultAndTheThirdStillRuns() async {
        let failure = AIToolsExecutionEnd.ended(.failed, command: .failed)
        let bench = Bench { [second] plan in plan == second ? failure : Self.updated }

        let items = await bench.run([first, second, third])

        #expect(items.map(\.state) == [.ended(Self.updated), .ended(failure), .ended(Self.updated)])
        #expect(bench.executed == [first, second, third], "nothing is tried again")
    }

    @Test func anUnconfirmedSecondItemHoldsTheRestOfItsCatalogOnly() async {
        let unknown = AIToolsExecutionEnd.ended(.unconfirmed, command: .done)
        let bench = Bench { [second] plan in plan == second ? unknown : Self.updated }

        let items = await bench.run([first, second, third, elsewhere])

        #expect(items.map(\.state) == [
            .ended(Self.updated), .ended(unknown), .held(.sharedCatalogUnknown), .ended(Self.updated),
        ])
        #expect(bench.executed == [first, second, elsewhere])
    }

    @Test(arguments: [
        (AIToolsExecutionEnd.ended(.unconfirmed, command: .failed), true),
        (.ended(.otherTarget, command: .done), true),
        (.ended(.updated, command: .tooLong), true),
        (.ended(.unchanged, command: .tooLong), true),
        (.ended(.unchanged, command: .stopped), true),
        (.ended(.unchanged, command: .unexpectedAnswer), true),
        (.notStarted(.alreadyRunning), true),
        (.ended(.updated, command: .unexpectedAnswer), false),
        (.ended(.updated, command: .failed), false),
        (.ended(.unchanged, command: .done), false),
        (.ended(.failed, command: .couldNotStart), false),
        (.notStarted(.stateUnreadable), false),
        (.notStarted(.changed([.candidate])), false),
        (.notStarted(.refused(.localChanges)), false),
        (.notStarted(.startNotSaved), false),
        (.notStarted(.earlierChangeOpen), false),
    ])
    func theEndOfAnItemDecidesWhetherItsCatalogIsStillKnown(end: AIToolsExecutionEnd, isHeld: Bool) async {
        let bench = Bench { [first] plan in plan == first ? end : Self.updated }

        let items = await bench.run([first, second])

        #expect(items.map(\.state) == [.ended(end), isHeld ? .held(.sharedCatalogUnknown) : .ended(Self.updated)])
    }

    // MARK: Plans that run only on their own

    @Test func anUnverifiedPlanIsHeldInABatchAndNeverReachesTheExecutor() async {
        let bench = Bench()

        let items = await bench.run([unverified, first], consents: [AIToolsUpdateConsent(points: [.hooks], plan: unverified)])

        #expect(items.map(\.state) == [.held(.notAllowedInBatch), .ended(Self.updated)])
        #expect(bench.executed == [first])
    }

    @Test func aPlanWhoseEditsCouldNotBeCheckedIsHeldInABatchAlsoWithItsConsent() async {
        let bench = Bench()
        let consent = AIToolsUpdateConsent(points: [.uncheckedEdits], plan: second)

        let batch = await bench.run([first, second], consents: [consent])
        #expect(batch.map(\.state) == [.ended(Self.updated), .held(.notAllowedInBatch)])

        let alone = await bench.run([second], consents: [consent])
        #expect(alone.map(\.state) == [.ended(Self.updated)])
    }

    @Test func anUnverifiedPlanOnItsOwnRunsWithItsConsent() async {
        let bench = Bench()
        let consent = AIToolsUpdateConsent(points: [.hooks], plan: unverified)

        let items = await bench.run([unverified], consents: [consent])

        #expect(items.map(\.state) == [.ended(Self.updated)])
        #expect(bench.consents == [consent])
    }

    // MARK: Cancelling

    @Test func cancellingMidwayShowsWhatWasDoneAndWhatWasNotStarted() async {
        let stopped = AIToolsExecutionEnd.ended(.unchanged, command: .stopped)
        let bench = Bench { [second] plan in
            guard plan == second else { return Self.updated }
            withUnsafeCurrentTask { $0?.cancel() }
            return stopped
        }

        let items = await Task { [first, second, third, elsewhere] in
            await bench.run([first, second, third, elsewhere])
        }.value

        #expect(items.map(\.state) == [.ended(Self.updated), .ended(stopped), .held(.cancelled), .held(.cancelled)])
        #expect(bench.executed == [first, second])
        #expect(bench.reports.last == items)
    }

    @Test func cancellingReachesTheRunningItem() async {
        let (reached, hasReached) = AsyncStream.makeStream(of: Void.self)
        let bench = Bench { _ in
            hasReached.yield()
            let (never, _) = AsyncStream.makeStream(of: Void.self)
            for await _ in never {}
            return Task.isCancelled ? .notStarted(.stopped) : Self.updated
        }

        let run = Task { [first, second] in await bench.run([first, second]) }
        for await _ in reached { break }
        run.cancel()

        #expect(await run.value.map(\.state) == [.ended(.notStarted(.stopped)), .held(.cancelled)])
    }

    // MARK: One write at a time

    @Test func twoRunsNeverOverlapAndBothFinish() async {
        let (reached, hasReached) = AsyncStream.makeStream(of: Void.self)
        let (released, release) = AsyncStream.makeStream(of: Void.self)
        let (queued, isQueued) = AsyncStream.makeStream(of: Void.self)
        let bench = Bench { [first] plan in
            if plan == first {
                hasReached.yield()
                for await _ in released { break }
            }
            return Self.updated
        }

        let earlier = Task { [first, second] in await bench.run([first, second]) }
        for await _ in reached { break }
        let later = Task { [elsewhere] in
            await bench.queue.run([elsewhere], consents: []) { _ in isQueued.yield() }
        }
        for await _ in queued { break }
        for _ in 0..<50 { await Task.yield() }
        release.yield()

        #expect(await earlier.value.map(\.state) == [.ended(Self.updated), .ended(Self.updated)])
        #expect(await later.value.map(\.state) == [.ended(Self.updated)])
        #expect(bench.executed == [first, second, elsewhere])
        #expect(bench.mostAtOnce == 1)
    }
}

/// A queue over an execution double that writes down what it was asked and how many ran at once.
private final class Bench: Sendable {
    private struct Seen {
        var executed: [AIToolsOperationPlan] = []
        var consents: [AIToolsUpdateConsent?] = []
        var reports: [[AIToolsQueueItem]] = []
        var active = 0
        var mostAtOnce = 0
    }

    let queue: AIToolsUpdateQueue
    private let seen: SeenBox

    private final class SeenBox: Sendable {
        let state = Mutex(Seen())
    }

    init(end: @escaping @Sendable (AIToolsOperationPlan) async -> AIToolsExecutionEnd = { _ in .ended(.updated, command: .done) }) {
        let seen = SeenBox()
        self.seen = seen
        queue = AIToolsUpdateQueue { plan, consent in
            seen.state.withLock {
                $0.executed.append(plan)
                $0.consents.append(consent)
                $0.active += 1
                $0.mostAtOnce = max($0.mostAtOnce, $0.active)
            }
            defer { seen.state.withLock { $0.active -= 1 } }
            return await end(plan)
        }
    }

    var executed: [AIToolsOperationPlan] { seen.state.withLock { $0.executed } }
    var consents: [AIToolsUpdateConsent?] { seen.state.withLock { $0.consents } }
    var reports: [[AIToolsQueueItem]] { seen.state.withLock { $0.reports } }
    var mostAtOnce: Int { seen.state.withLock { $0.mostAtOnce } }

    func run(_ plans: [AIToolsOperationPlan], consents: [AIToolsUpdateConsent] = []) async -> [AIToolsQueueItem] {
        await queue.run(plans, consents: consents) { [seen] items in
            seen.state.withLock { $0.reports.append(items) }
        }
    }
}
