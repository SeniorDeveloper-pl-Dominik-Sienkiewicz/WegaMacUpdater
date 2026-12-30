import Foundation
import MacUpdaterCore

extension AIToolsSourcesStore {
    /// The folders that Codex, Ollama, Cursor, Gemini CLI and the shared skills leave in the home
    /// folder. VS Code is not here, because having it says nothing about AI tools.
    private nonisolated static let toolFolders = [".codex", ".ollama", ".cursor", ".gemini", ".agents/skills"]

    /// The store of the running app. Only `MacUpdaterApp.swift` makes it.
    static func live(
        beside plugins: AIToolsStore, undos: @escaping @Sendable ([AIToolsItem]) async -> [AIToolsItem: AIToolsSkillUndo]
    ) -> AIToolsSourcesStore {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let providers: [any AIToolsSourceProviding] = [
            AIToolsSkillsSource(
                home: home, projectFolders: { AIToolsProjectFolders.folders(from: .standard) }, undos: undos
            ),
            AIToolsAgentCLISource.live(),
            AIToolsCodexSource(home: home),
            AIToolsGeminiSource(home: home),
            AIToolsEditorSource(home: home),
            AIToolsMCPSource.live(home: home),
            AIToolsModelsSource(),
        ]
        return AIToolsSourcesStore(providers: providers, plugins: plugins, findOtherTool: { hasOtherTool(in: home) })
    }

    nonisolated static func hasOtherTool(in home: URL) -> Bool {
        toolFolders.contains { FileManager.default.fileExists(atPath: home.appending(path: $0).path) }
    }
}
