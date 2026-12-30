/// What the configuration files of one client say about its MCP servers.
public struct MCPConfigReading: Equatable, Sendable {
    public let client: AIToolsAgent
    /// File by file in the order of `files`, by name within a file. A server that is turned off is
    /// listed as well.
    public private(set) var servers: [AIToolsMCPServer] = []
    /// Every place that was looked at, so that no server is never taken for a file that failed.
    public private(set) var files: [MCPConfigFile] = []

    init(client: AIToolsAgent) {
        self.client = client
    }

    mutating func add(
        _ content: MCPConfigContent,
        from place: MCPConfigPlace,
        scope: AIToolsScope,
        plugin: AIToolsPluginIdentity? = nil
    ) {
        files.append(MCPConfigFile(place: place, state: content.state))
        servers += content.servers.map {
            let server = AIToolsMCPServer(name: $0.name, client: client, scope: scope, plugin: plugin, launch: $0.launch)
            guard AIToolsMCPServerKind(server).install == .localProgram else { return server }
            return AIToolsMCPServer(
                name: $0.name, client: client, scope: scope, plugin: plugin, launch: $0.launch, programPlace: $0.programPlace
            )
        }
    }
}

public struct MCPConfigFile: Equatable, Sendable {
    public let place: MCPConfigPlace
    public let state: MCPConfigState
}

/// Where a client keeps servers, without a path of this Mac.
public enum MCPConfigPlace: Hashable, Sendable {
    case user
    /// The user's own servers for one project, which Claude Code keeps in the user's file.
    case local
    case project
    case managed
    /// The values Gemini CLI starts from before it reads the user's.
    case managedDefaults
    /// Claude Code's list of installed plugins.
    case pluginList
    case pluginServers(AIToolsPluginIdentity)
    case pluginManifest(AIToolsPluginIdentity)
    /// Gemini CLI's extensions, all of them together.
    case extensions
}

public enum MCPConfigState: Equatable, Sendable {
    case read
    case missing
    /// Something in the file is not in a known form: the servers found are not all there can be.
    case incomplete
    case damaged
    case noPermission
    /// A link leads out of the folder the file belongs to; it is not followed.
    case outside
}
