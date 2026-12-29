import Foundation
import MacUpdaterCore
import Synchronization
import Testing

@testable import WegaMacUpdater

@Suite("Plugin updates beside the rest of Wega") @MainActor
struct AIToolsUpdateWiringTests {
    private func exclusive(
        _ queue: FakeAIToolsUpdateQueue, _ mutex: UpgradeMutex, ready: @escaping @Sendable () async -> Void = {}
    ) -> AIToolsExclusiveQueue {
        AIToolsExclusiveQueue(queue: queue, mutex: mutex, ready: ready)
    }

    @Test func aPluginUpdateWaitsForAnotherUpdateAndHoldsTheLockItself() async {
        let mutex = UpgradeMutex()
        let wasBusy = Mutex<[Bool]>([])
        let queue = FakeAIToolsUpdateQueue { plans, _ in
            let isBusy = await mutex.isBusy
            wasBusy.withLock { $0.append(isBusy) }
            return plans.map { AIToolsQueueItem(plan: $0, state: .ended(.ended(.updated, command: .done))) }
        }
        #expect(mutex.acquire())
        let exclusive = exclusive(queue, mutex)
        let run = Task { await exclusive.run([AIToolsUpdateSamples.plan()], consents: []) { _ in } }
        for _ in 0..<50 { await Task.yield() }
        #expect(queue.calls.isEmpty, "another update is running")

        mutex.release()
        _ = await run.value

        #expect(queue.calls.count == 1)
        #expect(wasBusy.withLock { $0 } == [true])
        #expect(!mutex.isBusy)
    }

    @Test func stoppingWhileItWaitsLeavesTheOtherUpdateItsLock() async {
        let mutex = UpgradeMutex()
        let wasCancelled = Mutex(false)
        let queue = FakeAIToolsUpdateQueue { plans, _ in
            wasCancelled.withLock { $0 = Task.isCancelled }
            return plans.map { AIToolsQueueItem(plan: $0, state: .held(.cancelled)) }
        }
        #expect(mutex.acquire())
        let exclusive = exclusive(queue, mutex)
        let run = Task { await exclusive.run([AIToolsUpdateSamples.plan()], consents: []) { _ in } }
        for _ in 0..<50 { await Task.yield() }
        run.cancel()

        #expect(await run.value.map(\.state) == [.held(.cancelled)])
        #expect(wasCancelled.withLock { $0 }, "the queue starts nothing for a cancelled run")
        #expect(mutex.isBusy)
    }

    @Test func nothingRunsBeforeAnEarlierLaunchIsSettled() async {
        let order = Mutex<[String]>([])
        let queue = FakeAIToolsUpdateQueue { _, _ in
            order.withLock { $0.append("run") }
            return []
        }
        let exclusive = exclusive(queue, UpgradeMutex()) { order.withLock { $0.append("settled") } }

        _ = await exclusive.run([AIToolsUpdateSamples.plan()], consents: []) { _ in }

        #expect(order.withLock { $0 } == ["settled", "run"])
    }

    @Test func aRuleTakesAwayTheOfferAndTheCountButNotThePlugin() throws {
        let plugin = AIToolsPlugin(
            id: .plugin(AIToolsUpdateSamples.identity("formatter")), installedVersion: "1.9.0", installedRevision: nil,
            isEnabled: true, comparison: .newer, evidence: AIToolsSamples.evidence(offered: .version("1.10.0")),
            contents: .unknown
        )
        let key = AIToolsItem.plugin(AIToolsUpdateSamples.identity("formatter"), of: .claudeCode).key
        func rules(_ policy: UpdatePolicy) -> [String: UpdatePolicyEntry] {
            [key: UpdatePolicyEntry(key: key, displayName: "formatter", policy: policy)]
        }

        #expect(plugin.updateOffer(rules: [:]) != nil)
        for policy in [UpdatePolicy.ignored, .skipped(version: "1.10.0"), .pinned(version: "1.9.0")] {
            #expect(plugin.updateOffer(rules: rules(policy)) == nil, "\(policy)")
            #expect(AIToolsPluginListText.plugins([plugin], in: .available, rules: rules(policy)).isEmpty, "\(policy)")
            #expect(AIToolsPluginListText.plugins([plugin], in: .all, rules: rules(policy)).count == 1, "\(policy)")
        }
        #expect(plugin.updateOffer(rules: rules(.skipped(version: "1.9.5"))) != nil)

        withLanguage(.pl) {
            func band(_ rules: [String: UpdatePolicyEntry]) -> String? {
                AIToolsSectionText.band(
                    .list, result: AIToolsSamples.result(plugins: [plugin], catalogs: [], otherScopeCount: 0),
                    age: .current, isChecking: false, now: AIToolsSamples.checkedAt, rules: rules
                )?.summary
            }
            #expect(band([:])?.contains("nowszą") == true)
            #expect(band(rules(.ignored))?.contains("nowszą") == false)
            #expect(AIToolsPluginListText.detail(of: plugin, rules: rules(.ignored)).contains("reguła"))
            #expect(!AIToolsPluginListText.detail(of: plugin, rules: [:]).contains("reguła"))
        }
    }
}
