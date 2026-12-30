import Foundation

public extension AIToolsCodexPlugins {
    /// The plugins with a copy that Codex loads, for `MCPConfigReader.codex`.
    func configPlugins(home: URL) -> [MCPConfigPlugin] {
        plugins.compactMap { plugin in
            guard let directory = plugin.activeDirectory else { return nil }
            let copy = "\(plugin.identity.catalog)/\(plugin.identity.name)/\(directory)"
            let folder = home.appending(path: ".codex/plugins/cache/\(copy)", directoryHint: .isDirectory)
            return MCPConfigPlugin(identity: plugin.identity, folder: folder.path)
        }
    }
}
