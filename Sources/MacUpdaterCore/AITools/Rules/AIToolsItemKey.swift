import Foundation

extension AIToolsItem {
    /// The inverse of `key`: `nil` for the key of something else and for a text `key` cannot have written.
    public init?(key: String) {
        let parts = key.split(separator: ":", omittingEmptySubsequences: false).map { Self.unescaped(String($0)) }
        guard parts.count > 2, parts[0] == "ai",
              let item = Self.item(kind: parts[1], fields: Array(parts.dropFirst(2))),
              item.key == key else { return nil }
        self = item
    }

    private static func item(kind: String, fields: [String]) -> AIToolsItem? {
        switch (kind, fields.count) {
        case ("plugin", 3):
            guard let agent = AIToolsAgent(rawValue: fields[0]),
                  let identity = AIToolsPluginIdentity(key: fields[2], scope: AIToolsScope(name: fields[1]))
            else { return nil }
            return .plugin(identity, of: agent)
        case ("skill", 2):
            let agent = AIToolsAgent(rawValue: fields[0])
            guard agent != nil || fields[0] == "shared", !fields[1].isEmpty else { return nil }
            return .skill(name: fields[1], agent: agent)
        case ("cli", 1):
            return AIToolsAgent(rawValue: fields[0]).map(AIToolsItem.agentCLI)
        case ("mcp", 3), ("mcp", 4):
            guard let agent = AIToolsAgent(rawValue: fields[0]), !fields[2].isEmpty else { return nil }
            let scope = AIToolsScope(name: fields[1])
            guard fields.count == 4 else { return .mcpServer(name: fields[2], agent: agent, scope: scope) }
            return AIToolsPluginIdentity(key: fields[3], scope: scope).map {
                .mcpServer(name: fields[2], agent: agent, scope: scope, plugin: $0)
            }
        case ("extension", 3):
            guard let editor = AIToolsAgent(rawValue: fields[0]), !fields[2].isEmpty else { return nil }
            return .editorExtension(id: fields[2], editor: editor, profile: fields[1].isEmpty ? nil : fields[1])
        case ("model", 1):
            return fields[0].isEmpty ? nil : .model(name: fields[0])
        case ("uv", 1):
            return fields[0].isEmpty ? nil : .uvTool(name: fields[0])
        case ("gemini-extension", 1):
            return fields[0].isEmpty ? nil : .geminiExtension(name: fields[0])
        default:
            return nil
        }
    }

    private static func unescaped(_ part: String) -> String {
        part.replacingOccurrences(of: "%3A", with: ":").replacingOccurrences(of: "%25", with: "%")
    }
}
