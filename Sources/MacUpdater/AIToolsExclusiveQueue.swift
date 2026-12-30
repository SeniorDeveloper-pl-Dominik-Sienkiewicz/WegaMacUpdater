import MacUpdaterCore

/// Lets the queue of plugin updates run only while no other update of Wega does.
///
/// It holds the lock of all updates for the whole run, so an update of the `claude` command never
/// replaces it under a running plugin update, and quitting waits for both.
struct AIToolsExclusiveQueue: AIToolsUpdateQueueing {
    private static let retryInterval = Duration.milliseconds(250)

    let queue: any AIToolsUpdateQueueing
    let mutex: UpgradeMutex
    /// What has to end first: an earlier launch's unfinished updates and a catalog refresh.
    let ready: @Sendable () async -> Void

    func run(
        _ plans: [AIToolsOperationPlan], consents: [AIToolsUpdateConsent],
        progress: @escaping @Sendable ([AIToolsQueueItem]) -> Void
    ) async -> [AIToolsQueueItem] {
        await ready()
        while !Task.isCancelled {
            if await mutex.acquire() {
                let items = await queue.run(plans, consents: consents, progress: progress)
                await mutex.release()
                return items
            }
            try? await Task.sleep(for: Self.retryInterval)
        }
        // Nothing starts in a cancelled run; the queue only says so for each plan.
        return await queue.run(plans, consents: consents, progress: progress)
    }
}
