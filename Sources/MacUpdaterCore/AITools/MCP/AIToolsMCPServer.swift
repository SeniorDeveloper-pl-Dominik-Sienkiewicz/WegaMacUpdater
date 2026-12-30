/// One MCP server as a client's configuration names it. What the configuration holds beside these
/// fields (arguments, environment, headers, full addresses) can be a secret and has no place here.
public struct AIToolsMCPServer: Equatable, Sendable {
    public let name: String
    public let client: AIToolsAgent
    public let scope: AIToolsScope
    /// The plugin that brings the server, `nil` for one the user configured.
    public let plugin: AIToolsPluginIdentity?
    /// `nil` when the configuration does not say how the server starts.
    public let launch: AIToolsMCPLaunch?
    /// Kept only for a permanently installed program, the one kind that can belong to a package.
    public let programPlace: AIToolsMCPProgramPlace?

    public var item: AIToolsItem { .mcpServer(name: name, agent: client, scope: scope, plugin: plugin) }

    public init(
        name: String,
        client: AIToolsAgent,
        scope: AIToolsScope,
        plugin: AIToolsPluginIdentity?,
        launch: AIToolsMCPLaunch?,
        programPlace: AIToolsMCPProgramPlace? = nil
    ) {
        self.name = name
        self.client = client
        self.scope = scope
        self.plugin = plugin
        self.launch = launch
        self.programPlace = programPlace
    }
}

public enum AIToolsMCPLaunch: Equatable, Sendable {
    /// `program` is the last component of the command. `target` is the package, image or script that
    /// a launcher known to the reader was given; for any other program it is `nil`, because an
    /// argument of an unknown program can be a secret.
    case command(program: String, target: String?)
    /// Only the host: a path or a query can hold a token.
    case remote(host: String?)
}
