import Foundation
import MacUpdaterCore

/// The MCP servers of one client, each with the package it was linked to.
struct AIToolsMCPClientServers: Sendable {
    struct Server: Sendable {
        let server: AIToolsMCPServer
        /// `nil` for a server that is not a permanently installed program.
        let link: AIToolsMCPPackageLink?
    }

    let client: AIToolsAgent
    let files: [MCPConfigFile]
    let servers: [Server]
}

/// Reads the MCP servers set for the user in Claude Code, Codex and Gemini CLI. Servers of single
/// projects are not read: Wega does not know the user's projects.
struct AIToolsMCPSource: AIToolsSourceProviding {
    let source = AIToolsSource.mcpServers

    private let home: URL
    private let configuration: MCPConfigReader
    private let linker: @Sendable () async -> MCPPackageLinker

    /// `linker` is asked only when there is a program that may belong to a package.
    init(home: URL, configuration: MCPConfigReader, linker: @escaping @Sendable () async -> MCPPackageLinker) {
        self.home = home
        self.configuration = configuration
        self.linker = linker
    }

    func read() async -> AIToolsSourceReading {
        let (codexPlugins, areCodexPluginsRead) = await readCodexPlugins()
        let readings = [
            await configuration.claudeCode(project: nil),
            await configuration.codex(project: nil, plugins: codexPlugins),
            await configuration.geminiCLI(project: nil),
        ]
        let hasProgram = readings.contains { $0.servers.contains { $0.programPlace != nil } }
        let linker = hasProgram ? await linker() : nil
        let clients = readings.map { reading in
            AIToolsMCPClientServers(client: reading.client, files: reading.files, servers: reading.servers.map {
                .init(server: $0, link: linker?.link(for: $0))
            })
        }
        return AIToolsSourceReading { AIToolsMCPText.page(clients, areCodexPluginsRead: areCodexPluginsRead) }
    }

    private func readCodexPlugins() async -> (plugins: [MCPConfigPlugin], isRead: Bool) {
        switch try? await CodexPluginReader(home: home).read() {
        case .result(let found): (found.configPlugins(home: home), true)
        case .notFound: ([], true)
        case .failed, nil: ([], false)
        }
    }
}
