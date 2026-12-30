import Foundation
import MacUpdaterCore

extension AIToolsStore {
    /// The store of the running app. Only `MacUpdaterApp.swift` names it, so no test can read the
    /// real profile of Claude Code.
    static let shared: AIToolsStore = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let reader = ClaudePluginReader(home: home)
        let planning = AIToolsClaudePlanning(home: home, git: { AIToolsSkillsSource.commandLineGit() }, savedOriginals: .live())
        let (changes, change) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let store = AIToolsStore(
            reader: reader,
            refresher: ClaudeCatalogRefresh(
                runner: ProcessRunner(),
                home: home,
                locateCommand: { BinaryLocator().locateClaude() },
                knownCatalogs: { await reader.knownCatalogs() },
                environment: ProcessInfo.processInfo.environment,
                beforeRefresh: { await planning.saveOriginals(beforeRefreshOf: $0) }
            ),
            results: AIToolsSavedResult.live(),
            prober: AIToolsBackgroundProbe(ClaudeCodeProbe(home: home)) { change.yield() },
            defaults: .standard,
            now: { Date() }
        )
        // A new answer is acted on by a check, which also covers Claude Code that went away.
        Task { @MainActor in
            for await _ in changes { store.startCheck() }
        }
        return store
    }()
}
