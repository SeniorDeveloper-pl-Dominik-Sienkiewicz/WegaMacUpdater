import Foundation
import MacUpdaterCore
import Synchronization
import Testing
@testable import WegaMacUpdater

/// From the preview of one change through the consents to its end. The real executor runs over
/// doubles, so nothing on this Mac can change.
@Suite("AI tools change store") @MainActor
struct AIToolsChangeStoreTests {
    private typealias Samples = AIToolsChangeSamples

    @Test func aChangeStartsOnlyOnceEveryConsentIsGiven() async {
        let screen = Screen(Samples.download())
        await screen.preview()

        await screen.confirm()
        screen.store.set(.uncheckedContent, given: true)
        await screen.confirm()
        screen.store.set(.unknownTransferSize, given: true)
        screen.store.set(.uncheckedContent, given: false)
        await screen.confirm()
        #expect(screen.provider.changes == 0)

        screen.store.set(.uncheckedContent, given: true)
        await screen.confirm()
        #expect(screen.provider.changes == 1)
        #expect(screen.reads == [.models])
    }

    @Test func aSavedRuleKeepsTheUpdateAwayButNeverAnUndo() async {
        let plan = Samples.plan()
        let held = AIToolsRuleChoice.pin(Samples.old, exact: true).entry(for: plan.item)
        let screen = Screen(plan, rules: [plan.item.key: held])
        await screen.preview()
        #expect(screen.shown?.finding == .blocked(.heldByRule))
        await screen.confirm()
        #expect(screen.provider.changes == 0)

        let undo = Screen(Samples.plan(undoes: UUID(), method: .restore), rules: [plan.item.key: held])
        await undo.preview()
        #expect(undo.shown?.plan != nil)
    }

    @Test func aConsentThePlanDoesNotAskForIsNotTaken() async {
        let screen = Screen(Samples.plan(consents: [.uncheckedContent]))
        await screen.preview()
        screen.store.set(.unknownTransferSize, given: true)
        #expect(screen.shown?.consents == [])
    }

    @Test func aClosedPreviewChangesNothing() async {
        let screen = Screen(Samples.plan())
        await screen.preview()
        screen.store.close()
        await screen.confirm()
        #expect(screen.store.phase == .idle)
        #expect(screen.provider.changes == 0)
        #expect(screen.reads.isEmpty)
    }

    @Test func aPreparationClosedInTheMeantimeOpensNoPreview() async {
        let screen = Screen(Samples.plan())
        screen.store.prepare(Samples.request(screen.provider.plan))
        let preparation = screen.store.work
        screen.store.close()
        await preparation?.value
        #expect(screen.store.phase == .idle)
    }

    @Test func turningTheSectionOffEndsAPreparationAndAPreviewUnconfirmed() async {
        let preparing = Screen(Samples.plan())
        preparing.store.prepare(Samples.request(preparing.provider.plan))
        let preparation = preparing.store.work
        preparing.store.sectionSwitchedOff()
        await preparation?.value
        #expect(preparing.store.phase == .idle)

        let shown = Screen(Samples.plan())
        await shown.preview()
        shown.store.sectionSwitchedOff()
        await shown.confirm()
        #expect(shown.store.phase == .idle)
        #expect(shown.provider.changes == 0)
    }

    @Test func turningTheSectionOffLeavesARunAndItsResult() async {
        let (gate, open) = AsyncStream<Never>.makeStream()
        let screen = Screen(Samples.plan()) { _ in
            for await _ in gate {}
            return .done
        }
        await screen.preview()
        screen.store.confirm()
        await screen.until { $0.provider.changes == 1 }
        screen.store.sectionSwitchedOff()
        open.finish()
        await screen.store.work?.value
        #expect(screen.result?.end == .ended(.updated, command: .done))

        screen.store.sectionSwitchedOff()
        #expect(screen.result != nil)
    }

    @Test func aFailedReadIsToldAndOffersNothingToConfirm() async {
        let store = AIToolsChangeStore(.init(
            finding: { _ in throw CocoaError(.fileReadNoPermission) }, run: { _, _, _ in .notStarted(.stopped) },
            readAgain: { _ in }, afterChange: { _ in nil }
        ))
        let request = Samples.request(Samples.plan())
        store.prepare(request)
        await store.work?.value
        store.confirm()
        #expect(store.phase == .preview(AIToolsChangePreview(request: request, finding: .blocked(.unreadable))))
    }

    @Test func oneRunAtATimeStaysOpenUntilItHasStopped() async throws {
        let screen = Screen(Samples.plan()) { _ in
            await untilCancelled()
            return .stopped
        }
        await screen.preview()
        screen.store.confirm()
        let run = try #require(screen.store.work)
        let changing = AIToolsChangeStore.Phase.running(screen.provider.plan, .changing(nil), isStopping: false)
        await screen.until { $0.store.phase == changing }

        screen.store.confirm()
        screen.store.prepare(Samples.request(screen.provider.plan))
        screen.store.close()
        #expect(screen.store.phase == changing)

        screen.store.stop()
        guard case .running(_, _, isStopping: true) = screen.store.phase else {
            Issue.record("a stopped run closed before its end was known")
            return
        }
        await run.value
        screen.store.confirm()
        #expect(screen.provider.changes == 1)
        #expect(screen.reads == [.skills])
    }

    @Test func theRunShowsTheTransfer() async {
        let (gate, open) = AsyncStream<Never>.makeStream()
        let progress = AIToolsTransferProgress(completedBytes: 5, totalBytes: 10)
        let screen = Screen(Samples.plan()) { report in
            report(progress)
            for await _ in gate {}
            return .done
        }
        await screen.preview()
        screen.store.confirm()
        let running = AIToolsChangeStore.Phase.running(screen.provider.plan, .changing(progress), isStopping: false)
        await screen.until { $0.store.phase == running }
        #expect(screen.store.phase == running)
        open.finish()
        await screen.store.work?.value
        #expect(screen.result?.end == .ended(.updated, command: .done))
    }

    @Test func whatTheChangeMeansForOthersIsAskedAlsoAfterAStoppedRun() async {
        let wasCancelled = Mutex<[Bool]>([])
        let sentence: @Sendable () -> String = { tr("Bez zmiany") }
        let screen = Screen(Samples.plan(Samples.tool, method: .uv), change: { _ in
            await untilCancelled()
            return .stopped
        }, afterChange: { item in
            wasCancelled.withLock { $0.append(Task.isCancelled) }
            return item == Samples.tool ? sentence : nil
        })
        await screen.preview()
        screen.store.confirm()
        await screen.until { $0.provider.changes == 1 }
        screen.store.stop()
        await screen.store.work?.value
        let note = screen.result?.note
        #expect(withLanguage(.en) { note?.text } == "No change")
        #expect(withLanguage(.pl) { note?.text } == "Bez zmiany", "the language changed while the result was open")
        #expect(wasCancelled.withLock { $0 } == [false])
    }

    @Test func nothingIsSaidAboutOthersWhenNothingChanged() async {
        let plan = Samples.plan(candidate: .init(revision: Samples.old))
        let result = AIToolsChangeResult(plan: plan, end: .ended(.unchanged, command: .done))
        #expect(!result.hasChanged)
        #expect(!AIToolsChangeResult(plan: plan, end: .notStarted(.changed)).hasChanged)
    }

    @Test func theChangeHoldsTheLockOfAllUpdatesFromStartToEnd() async {
        let mutex = UpgradeMutex()
        let wasBusy = Mutex<[Bool]>([])
        let screen = Screen(Samples.plan(), mutex: mutex, change: { _ in
            let isBusy = await mutex.isBusy
            wasBusy.withLock { $0.append(isBusy) }
            return .done
        })
        await screen.preview()
        #expect(mutex.acquire())
        screen.store.confirm()
        for _ in 0..<50 { await Task.yield() }
        #expect(screen.provider.changes == 0, "another update is running")

        mutex.release()
        await screen.store.work?.value
        #expect(wasBusy.withLock { $0 } == [true])
        #expect(!mutex.isBusy)
    }

    @Test func stoppingWhileItWaitsStartsNothingAndLeavesTheOtherUpdateItsLock() async {
        let mutex = UpgradeMutex()
        let screen = Screen(Samples.plan(), mutex: mutex)
        await screen.preview()
        #expect(mutex.acquire())
        screen.store.confirm()
        for _ in 0..<50 { await Task.yield() }
        screen.store.stop()
        await screen.store.work?.value

        #expect(screen.result?.end == .notStarted(.stopped))
        #expect(screen.provider.changes == 0)
        #expect(mutex.isBusy)
    }

    // MARK: - Holding what an undo restored

    @Test func onlyAProvenUndoOffersToHoldTheRestoredVersion() {
        let undo = Samples.plan(undoes: UUID(), method: .restore)
        for outcome in AIToolsOperationOutcome.allCases {
            let pin = AIToolsChangeResult(plan: undo, end: .ended(outcome, command: .done)).pin
            #expect(pin == (outcome == .updated ? .pin(Samples.new, exact: true) : nil), "\(outcome)")
        }
        #expect(AIToolsChangeResult(plan: undo, end: .notStarted(.changed)).pin == nil)
        #expect(AIToolsChangeResult(plan: Samples.plan(), end: .ended(.updated, command: .done)).pin == nil)
    }

    @Test func aLabelBothSidesShareIsNotHeld() {
        func pin(_ now: String, _ restored: String) -> AIToolsRuleChoice? {
            AIToolsChangeResult(plan: Samples.plan(
                undoes: UUID(), method: .restore, installed: .init(version: now, revision: Samples.old),
                candidate: .init(version: restored, revision: Samples.new)
            ), end: .ended(.updated, command: .done)).pin
        }
        #expect(pin("2.0", "1.0") == .pin("1.0", exact: true))
        #expect(pin("1.0", "1.0") == .pin(Samples.new, exact: true))
    }

    // MARK: - Doubles

    @MainActor
    private final class Screen {
        let provider: FakeAIToolsChangeProvider
        private(set) var reads: [AIToolsSource] = []
        private(set) lazy var store = AIToolsChangeStore.live(
            provider: { [provider] _ in provider },
            executor: AIToolsChangeExecutor(
                provider: { [provider] _ in provider }, copies: FakeAIToolsRecoveryCopies(),
                journal: AIToolsOperationJournal(storage: MemoryUpdateJournalStorage())
            ),
            mutex: mutex, rules: { [rules] in rules }, after: {}, readAgain: { [weak self] in self?.reads.append($0) }, afterChange: afterChange
        )
        private let mutex: UpgradeMutex
        private let rules: [String: UpdatePolicyEntry]
        private let afterChange: @Sendable (AIToolsItem) async -> (@Sendable () -> String)?

        init(_ plan: AIToolsChangePlan, mutex: UpgradeMutex = UpgradeMutex(),
             rules: [String: UpdatePolicyEntry] = [:],
             change: @escaping @Sendable (FakeAIToolsChangeProvider.Progress) async -> AIToolsChangeCommandEnd = { _ in .done },
             afterChange: @escaping @Sendable (AIToolsItem) async -> (@Sendable () -> String)? = { _ in nil }) {
            provider = FakeAIToolsChangeProvider(plan, change: change)
            self.mutex = mutex
            self.rules = rules
            self.afterChange = afterChange
        }

        var shown: AIToolsChangePreview? { if case .preview(let preview) = store.phase { preview } else { nil } }
        var result: AIToolsChangeResult? { if case .ended(let result) = store.phase { result } else { nil } }

        func preview() async {
            store.prepare(AIToolsChangeSamples.request(provider.plan, on: provider.plan.method == .ollama ? .models : .skills))
            await store.work?.value
        }

        /// Confirms and waits for the run, if one began.
        func confirm() async {
            store.confirm()
            if case .running = store.phase { await store.work?.value }
        }

        func until(_ condition: (Screen) -> Bool) async {
            for _ in 0..<200_000 where !condition(self) { await Task.yield() }
        }
    }
}

private func untilCancelled() async {
    let (never, open) = AsyncStream<Never>.makeStream()
    for await _ in never {}
    open.finish()
}
