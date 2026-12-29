import Foundation

extension AIToolsSourcesStore {
    /// The folders that Codex, Ollama, Cursor, Gemini CLI and the shared skills leave in the home
    /// folder. VS Code is not here, because having it says nothing about AI tools.
    private nonisolated static let toolFolders = [".codex", ".ollama", ".cursor", ".gemini", ".agents/skills"]

    /// The store of the running app. Only `MacUpdaterApp.swift` makes it.
    static func live(beside plugins: AIToolsStore) -> AIToolsSourcesStore {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return AIToolsSourcesStore(providers: [], plugins: plugins, findOtherTool: { hasOtherTool(in: home) })
    }

    nonisolated static func hasOtherTool(in home: URL) -> Bool {
        toolFolders.contains { FileManager.default.fileExists(atPath: home.appending(path: $0).path) }
    }
}
