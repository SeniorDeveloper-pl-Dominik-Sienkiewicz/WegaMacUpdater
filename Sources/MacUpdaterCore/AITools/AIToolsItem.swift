import Foundation

/// One thing of the AI tools that a saved rule or a history entry can name.
public enum AIToolsItem: Hashable, Sendable {
    case plugin(AIToolsPluginIdentity, of: AIToolsAgent)
    /// `agent` is the one whose folder really holds the skill, `nil` for the folder agents share.
    case skill(name: String, agent: AIToolsAgent?)
    case agentCLI(AIToolsAgent)
    /// `plugin` is the one that brings the server, `nil` for a server the user configured.
    case mcpServer(name: String, agent: AIToolsAgent, scope: AIToolsScope, plugin: AIToolsPluginIdentity? = nil)
    /// `profile` is the editor's own identifier of a profile, `nil` for its default one.
    case editorExtension(id: String, editor: AIToolsAgent, profile: String?)
    case model(name: String)
    /// A program installed by `uv tool`, by the name of its package.
    case uvTool(name: String)
    /// An extension of Gemini CLI of the user's scope, by its own name.
    case geminiExtension(name: String)

    /// Stays the same between checks and versions. No key of an app or a package begins with `ai:`.
    public var key: String {
        let parts = switch self {
        case .plugin(let identity, let agent):
            ["plugin", agent.rawValue, identity.scope.name, identity.claudeKey]
        case .skill(let name, let agent): ["skill", agent?.rawValue ?? "shared", name]
        case .agentCLI(let agent): ["cli", agent.rawValue]
        case .mcpServer(let name, let agent, let scope, let plugin):
            ["mcp", agent.rawValue, scope.name, name] + (plugin.map { [$0.claudeKey] } ?? [])
        case .editorExtension(let id, let editor, let profile):
            ["extension", editor.rawValue, profile ?? "", id.lowercased()]
        case .model(let name): ["model", name]
        case .uvTool(let name): ["uv", name]
        case .geminiExtension(let name): ["gemini-extension", name]
        }
        return (["ai"] + parts.map(Self.escaped)).joined(separator: ":")
    }

    /// A colon inside a part must not read as the end of that part.
    private static func escaped(_ part: String) -> String {
        part.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: ":", with: "%3A")
    }
}

private extension AIToolsScope {
    var name: String {
        switch self {
        case .user: "user"
        case .project: "project"
        case .local: "local"
        case .managed: "managed"
        case .other(let name): name
        }
    }
}
