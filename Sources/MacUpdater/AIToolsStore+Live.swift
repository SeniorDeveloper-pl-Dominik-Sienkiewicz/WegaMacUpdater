import Foundation
import MacUpdaterCore

extension AIToolsStore {
    /// The store of the running app. Only `MacUpdaterApp.swift` names it, so no test can read the
    /// real profile of Claude Code.
    static let shared: AIToolsStore = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let reader = ClaudePluginReader(home: home)
        return AIToolsStore(
            reader: reader,
            refresher: ClaudeCatalogRefresh(
                runner: ProcessRunner(),
                home: home,
                locateCommand: { BinaryLocator().locateClaude() },
                knownCatalogs: { await reader.knownCatalogs() },
                environment: ProcessInfo.processInfo.environment
            ),
            results: AIToolsSavedResult.live(),
            prober: ClaudeCodeProbe(home: home),
            defaults: .standard,
            now: { Date() }
        )
    }()
}
