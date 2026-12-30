import Foundation

/// Settles the plugin updates an earlier run of Wega started and never finished, by a fresh read of what is
/// installed. ``AIToolsInterruptedChanges`` does the same for skills, uv tools and models. It is given nothing that could run a command.
public struct AIToolsInterruptedOperations: Sendable {
    public struct Settled: Equatable, Sendable {
        public let operation: AIToolsOperationRecord
        public let outcome: AIToolsOperationOutcome
    }

    private let journal: AIToolsOperationJournal
    private let reader: any AIToolsReading
    private let planning: any AIToolsUpdatePlanning
    private let now: @Sendable () -> Date

    public init(
        journal: AIToolsOperationJournal,
        reader: any AIToolsReading,
        planning: any AIToolsUpdatePlanning,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.journal = journal
        self.reader = reader
        self.planning = planning
        self.now = now
    }

    /// Gives the operations whose outcome was saved. One that could not be saved stays open for the
    /// next launch. Throws when the journal cannot be read, or on cancellation, which settles nothing more.
    @discardableResult
    public func settle() async throws -> [Settled] {
        let operations = try await journal.interrupted().filter { $0.changedItem == nil }
        guard !operations.isEmpty else { return [] }

        let plugins = try await installedPlugins()
        var settled: [Settled] = []
        for operation in operations {
            let facts = try await facts(of: plugins[operation.item], operation: operation.id)
            do {
                let outcome = try await journal.settle(operation.id, reading: facts, at: now())
                WegaLog.log(
                    .info, .app, "Interrupted AI tools operation settled: \(outcome.rawValue)", operationID: operation.id
                )
                settled.append(Settled(operation: operation, outcome: outcome))
            } catch is AIToolsOperationJournalError {
                // The journal logs what it could not save; anything else was settled meanwhile.
                continue
            }
        }
        return settled
    }

    /// The plugins read now, by the key a record holds. A record's own text is never turned into a plugin.
    private func installedPlugins() async throws -> [String: AIToolsPluginIdentity] {
        // Whether the command is there only tells an empty profile from a missing one.
        guard case .result(let result) = try await reader.check(commandFound: false, at: now()) else { return [:] }
        let identities = result.plugins.compactMap { plugin -> AIToolsPluginIdentity? in
            guard case .plugin(let identity) = plugin.id else { return nil }
            return identity
        }
        return Dictionary(
            identities.map { (AIToolsItem.plugin($0, of: .claudeCode).key, $0) }, uniquingKeysWith: { first, _ in first }
        )
    }

    /// `nil` when the plugin was not found or could not be read.
    private func facts(of plugin: AIToolsPluginIdentity?, operation: UUID) async throws -> AIToolsInstalledFacts? {
        guard let plugin else { return nil }
        let facts: AIToolsInstalledFacts?
        do {
            facts = try await planning.installed(plugin)
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            let nsError = error as NSError
            WegaLog.log(
                .warning, .app, "Interrupted AI tools operation: read failed: \(nsError.domain), code \(nsError.code)",
                operationID: operation
            )
            return nil
        }
        try Task.checkCancellation()
        return facts
    }
}
