import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

/// From chosen plugins through the preview and the consent to the queue. The real admission rule
/// decides; planning and the queue are doubles, so no command can run.
@Suite("AI tools update store") @MainActor
struct AIToolsUpdateStoreTests {
    private typealias Samples = AIToolsUpdateSamples

    @Test func theQueueGetsTheVeryPlansOfThePreview() async throws {
        let plans = [Samples.plan("formatter"), Samples.plan("linter", candidate: .version("2.0.0"))]
        let screen = Screen(plans)

        let preview = try await screen.preview(plans)
        #expect(preview.agreedPlans == plans)
        #expect(screen.queue.calls.isEmpty, "a preview runs nothing")
        await screen.confirm()

        #expect(screen.queue.calls == [.init(plans: plans, hookConsents: [])])
        #expect(screen.reads == 1)
    }

    @Test func decliningThePreviewRunsNothing() async throws {
        let plan = Samples.plan()
        let screen = Screen([plan])

        _ = try await screen.preview([plan])
        screen.store.close()
        await screen.confirm()

        #expect(screen.store.phase == .idle)
        #expect(screen.queue.calls.isEmpty)
    }

    @Test func nothingChosenOpensNothing() {
        let screen = Screen([])
        screen.store.prepare([])
        #expect(screen.store.phase == .idle)
    }

    @Test func aPreparationClosedInTheMeantimeOpensNoPreview() async throws {
        let plan = Samples.plan()
        let screen = Screen([plan])

        screen.store.prepare([plan.identity])
        let preparation = try #require(screen.store.work)
        screen.store.close()
        await preparation.value

        #expect(screen.store.phase == .idle)
    }

    @Test func aHookConsentCoversOnlyThePlanItWasGivenFor() async throws {
        let agreed = Samples.plan("formatter", changes: [Samples.newHook])
        let other = Samples.plan("linter", changes: [Samples.newHook])
        let screen = Screen([agreed, other])

        let preview = try await screen.preview([agreed, other])
        #expect(preview.consents.isEmpty && preview.agreedPlans.isEmpty, "no consent is ticked at the start")
        await screen.confirm()
        #expect(screen.queue.calls.isEmpty)

        screen.store.set(.init(kind: .hooks, plan: agreed), given: true)
        await screen.confirm()
        #expect(screen.queue.calls == [.init(plans: [agreed], hookConsents: [AIToolsHookConsent(plan: agreed)])])
    }

    @Test func aConsentForAnotherVersionOfThePluginCountsForNothing() async throws {
        let shown = Samples.plan(candidate: .version("1.11.0"), changes: [Samples.newHook])
        let earlier = Samples.plan(candidate: .version("1.10.0"), changes: [Samples.newHook])
        let screen = Screen([shown])

        _ = try await screen.preview([shown])
        screen.store.set(.init(kind: .hooks, plan: earlier), given: true)
        await screen.confirm()

        #expect(screen.queue.calls.isEmpty)
    }

    @Test func aConsentTakenBackCountsNoMore() async throws {
        let plan = Samples.plan(changes: [Samples.newHook])
        let screen = Screen([plan])
        let consent = AIToolsUpdateConsent(kind: .hooks, plan: plan)

        _ = try await screen.preview([plan])
        screen.store.set(consent, given: true)
        screen.store.set(consent, given: false)
        await screen.confirm()

        #expect(screen.queue.calls.isEmpty)
    }

    @Test func anUnverifiedPluginCannotEnterABatch() async throws {
        let unverified = Samples.plan("mystery", isComplete: false)
        let plain = Samples.plan("formatter")
        let screen = Screen([unverified, plain])

        let preview = try await screen.preview([unverified, plain])
        #expect(preview.entries.first?.finding == .onlyAlone(unverified))
        screen.store.set(.init(kind: .unverifiedChanges, plan: unverified), given: true)
        await screen.confirm()

        #expect(screen.queue.calls == [.init(plans: [plain], hookConsents: [])])
    }

    @Test func anUnverifiedPluginAloneNeedsAConsentOfItsOwn() async throws {
        let plan = Samples.plan("mystery", isComplete: false)
        let screen = Screen([plan])

        _ = try await screen.preview([plan])
        await screen.confirm()
        #expect(screen.queue.calls.isEmpty)

        screen.store.set(.init(kind: .unverifiedChanges, plan: plan), given: true)
        await screen.confirm()
        #expect(screen.queue.calls == [.init(plans: [plan], hookConsents: [AIToolsHookConsent(plan: plan)])])
    }

    @Test func aKnownHookOfAnUnverifiedPluginNeedsBothConsents() async throws {
        let plan = Samples.plan("mystery", changes: [Samples.newHook], isComplete: false)
        let screen = Screen([plan])

        _ = try await screen.preview([plan])
        screen.store.set(.init(kind: .unverifiedChanges, plan: plan), given: true)
        await screen.confirm()
        #expect(screen.queue.calls.isEmpty)

        screen.store.set(.init(kind: .hooks, plan: plan), given: true)
        await screen.confirm()
        #expect(screen.queue.calls.count == 1)
    }

    @Test func whatIsRefusedUnreadableOrUpToDateNeverReachesTheQueue() async throws {
        let plan = Samples.plan("formatter")
        let refused = Samples.plan("bad name")
        let current = Samples.identity("current"), broken = Samples.identity("broken")
        let screen = Screen([plan, refused], unreadable: [broken])

        let preview = try await screen.preview([plan.identity, refused.identity, current, broken])
        #expect(preview.entries.map(\.finding) == [
            .planned(plan, asksForHooks: false), .refused(refused, .nameNotAccepted), .nothingToUpdate, .unreadable,
        ])
        await screen.confirm()

        #expect(screen.queue.calls.map(\.plans) == [[plan]])
    }

    @Test func oneRunAtATimeAndARepeatNeedsANewPreview() async throws {
        let plan = Samples.plan()
        let queue = FakeAIToolsUpdateQueue { plans, _ in
            // Ends only when the run is cancelled.
            let (never, open) = AsyncStream<Never>.makeStream()
            for await _ in never {}
            open.finish()
            return plans.map { AIToolsQueueItem(plan: $0, state: .held(.cancelled)) }
        }
        let screen = Screen([plan], queue: queue)
        _ = try await screen.preview([plan])
        screen.store.confirm()
        let run = try #require(screen.store.work)

        screen.store.confirm()
        screen.store.prepare([plan.identity])
        screen.store.close()
        guard case .running = screen.store.phase else {
            Issue.record("the run is no longer shown")
            return
        }

        screen.store.stop()
        await run.value
        screen.store.confirm()
        #expect(queue.calls.count == 1)
        #expect(screen.store.phase == .ended([AIToolsQueueItem(plan: plan, state: .held(.cancelled))], wasStopped: true))
        #expect(screen.reads == 1, "the list is read again after a stopped run too")
    }

    @Test func theRunShowsWhatTheQueueReports() async throws {
        let plan = Samples.plan()
        let (gate, open) = AsyncStream<Never>.makeStream()
        let queue = FakeAIToolsUpdateQueue { plans, progress in
            progress(plans.map { AIToolsQueueItem(plan: $0, state: .running) })
            for await _ in gate {}
            return plans.map { AIToolsQueueItem(plan: $0, state: .ended(.ended(.unchanged, command: .done))) }
        }
        let screen = Screen([plan], queue: queue)
        _ = try await screen.preview([plan])
        screen.store.confirm()
        let run = try #require(screen.store.work)

        let running = AIToolsUpdateStore.Phase.running([AIToolsQueueItem(plan: plan, state: .running)], isStopping: false)
        for _ in 0..<100_000 where screen.store.phase != running { await Task.yield() }
        #expect(screen.store.phase == running)

        open.finish()
        await run.value
        #expect(screen.store.phase == .ended(
            [AIToolsQueueItem(plan: plan, state: .ended(.ended(.unchanged, command: .done)))], wasStopped: false
        ))
    }

    /// The store over doubles.
    @MainActor
    private final class Screen {
        let queue: FakeAIToolsUpdateQueue
        private(set) var reads = 0
        private(set) lazy var store = AIToolsUpdateStore(.init(
            planning: planning,
            admission: AIToolsAdmissionRule { [planning] in await planning.facts(for: $0) },
            queue: queue,
            readPluginsAgain: { [weak self] in self?.reads += 1 }
        ))
        private let planning: FakeAIToolsPlanning

        init(_ plans: [AIToolsOperationPlan], unreadable: Set<AIToolsPluginIdentity> = [],
             queue: FakeAIToolsUpdateQueue = FakeAIToolsUpdateQueue()) {
            planning = FakeAIToolsPlanning(plans: Dictionary(uniqueKeysWithValues: plans.map { ($0.identity, $0) }),
                                           unreadable: unreadable)
            self.queue = queue
        }

        func preview(_ plans: [AIToolsOperationPlan]) async throws -> AIToolsUpdatePreview {
            try await preview(plans.map(\.identity))
        }

        func preview(_ plugins: [AIToolsPluginIdentity]) async throws -> AIToolsUpdatePreview {
            store.prepare(plugins)
            await store.work?.value
            guard case .preview(let preview) = store.phase else { throw NoPreview() }
            return preview
        }

        /// Confirms and waits for the run, if one began.
        func confirm() async {
            store.confirm()
            if case .running = store.phase { await store.work?.value }
        }

        private struct NoPreview: Error {}
    }
}
