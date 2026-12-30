import MacUpdaterCore

extension AIToolsChangeStore {
    /// The store of the running app over its one executor. Every change waits for `earlierWork` and
    /// for the lock of all updates, and holds that lock to its end.
    static func live(
        provider: @escaping @Sendable (AIToolsChangeTarget) -> (any AIToolsChangeProviding)?,
        executor: AIToolsChangeExecutor, mutex: UpgradeMutex = .shared,
        rules: @escaping @MainActor () -> [String: UpdatePolicyEntry],
        after earlierWork: @escaping @Sendable () async -> Void,
        readAgain: @escaping @MainActor (AIToolsSource) -> Void,
        afterChange: @escaping @Sendable (AIToolsItem) async -> (@Sendable () -> String)? = { _ in nil }
    ) -> AIToolsChangeStore {
        let lock = AIToolsUpdateLock(mutex: mutex, ready: earlierWork)
        return AIToolsChangeStore(.init(
            finding: {
                let finding = try await provider($0)?.finding(for: $0) ?? .blocked(.notSupported)
                return finding.respecting(await rules())
            },
            run: { plan, consents, progress in
                await lock.hold { await executor.run(plan, consents: consents, progress: progress) } ?? .notStarted(.stopped)
            },
            readAgain: readAgain,
            afterChange: afterChange
        ))
    }
}
