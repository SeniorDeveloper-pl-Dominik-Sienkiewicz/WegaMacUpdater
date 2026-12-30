import MacUpdaterCore

/// The lock of all updates of Wega, for one piece of work on AI tools.
///
/// It is held for the whole work, so an update of a command never replaces it under a running
/// change, and quitting waits for both.
struct AIToolsUpdateLock: Sendable {
    private static let retryInterval = Duration.milliseconds(250)

    let mutex: UpgradeMutex
    /// What has to end first, such as settling what an earlier launch left unfinished.
    let ready: @Sendable () async -> Void

    /// `nil` when the task was cancelled before the lock was free; `work` then never began.
    func hold<Result: Sendable>(for work: @Sendable () async -> Result) async -> Result? {
        await ready()
        while !Task.isCancelled {
            if await mutex.acquire() {
                let result = await work()
                await mutex.release()
                return result
            }
            try? await Task.sleep(for: Self.retryInterval)
        }
        return nil
    }
}

/// Lets the queue of plugin updates run only while no other update of Wega does.
struct AIToolsExclusiveQueue: AIToolsUpdateQueueing {
    let queue: any AIToolsUpdateQueueing
    let mutex: UpgradeMutex
    /// What has to end first: an earlier launch's unfinished updates and a catalog refresh.
    let ready: @Sendable () async -> Void

    func run(
        _ plans: [AIToolsOperationPlan], consents: [AIToolsUpdateConsent],
        progress: @escaping @Sendable ([AIToolsQueueItem]) -> Void
    ) async -> [AIToolsQueueItem] {
        let lock = AIToolsUpdateLock(mutex: mutex, ready: ready)
        if let items = await lock.hold(for: { await queue.run(plans, consents: consents, progress: progress) }) {
            return items
        }
        // Nothing starts in a cancelled run; the queue only says so for each plan.
        return await queue.run(plans, consents: consents, progress: progress)
    }
}
