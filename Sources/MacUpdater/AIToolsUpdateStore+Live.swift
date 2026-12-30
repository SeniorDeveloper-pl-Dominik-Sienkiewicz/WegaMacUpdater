import Foundation
import MacUpdaterCore

/// The store of the running app. Only `MacUpdaterApp.swift` makes it, once, so no test can reach the
/// real profile of Claude Code.
extension AIToolsUpdateStore {
    nonisolated static let journal = AIToolsOperationJournal()

    /// No update starts before `earlierWork` has ended.
    static func live(beside plugins: AIToolsStore, after earlierWork: @escaping @Sendable () async -> Void) -> AIToolsUpdateStore {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let planning = AIToolsClaudePlanning(home: home, git: { AIToolsSkillsSource.commandLineGit() }, savedOriginals: .live())
        let admission = AIToolsAdmissionRule { await planning.facts(for: $0) }
        let executor = AIToolsPlanExecutor(.init(
            runner: ProcessRunner(),
            home: home,
            locateCommand: { BinaryLocator().locateClaude() },
            environment: ProcessInfo.processInfo.environment,
            readPlan: { try await planning.plan(for: $0) },
            readInstalled: { try await planning.installed($0) },
            admission: admission,
            journal: journal
        ))
        return AIToolsUpdateStore(.init(
            planning: planning,
            admission: admission,
            queue: AIToolsExclusiveQueue(
                queue: AIToolsUpdateQueue(executor: executor), mutex: .shared,
                ready: {
                    await earlierWork()
                    // A catalog refresh writes the same files, also while a stopped one is still ending.
                    await plugins.refreshTask?.value
                }
            ),
            readPluginsAgain: { plugins.checkAgain() },
            readText: { [reader = ClaudePluginPreviewText(planning: planning)] in await reader.text(for: $0) }
        ))
    }

    /// Settles, by reading alone, what an earlier launch left unfinished.
    nonisolated static func settleInterrupted() async {
        let home = FileManager.default.homeDirectoryForCurrentUser
        do {
            try await AIToolsInterruptedOperations(
                journal: journal, reader: ClaudePluginReader(home: home), planning: AIToolsClaudePlanning(home: home, git: { nil })
            ).settle()
        } catch {
            // The text of an error can hold a path.
            WegaLog.warning(.app, "Interrupted AI tools operations could not be settled: \(type(of: error))")
        }
    }
}
