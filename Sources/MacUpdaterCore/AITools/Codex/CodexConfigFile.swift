import Foundation

/// A value of `~/.codex/config.toml`. It can be a secret, so a reader takes the fields it knows and
/// never shows, saves or logs a value as a whole.
enum CodexConfigValue: Equatable, Sendable {
    case string(String)
    case bool(Bool)
    case array([CodexConfigValue])
    case table([String: CodexConfigValue])
    /// A number or a date, which no reader needs.
    case other

    var text: String? { if case .string(let text) = self { text } else { nil } }
    var flag: Bool? { if case .bool(let flag) = self { flag } else { nil } }
    var items: [CodexConfigValue]? { if case .array(let items) = self { items } else { nil } }
    var fields: [String: CodexConfigValue]? { if case .table(let fields) = self { fields } else { nil } }
}

/// Reads the TOML that Codex keeps its plugins, catalogs and MCP servers in.
enum CodexConfigFile {
    /// `nil` when the file is damaged: a part that was read is never taken for the whole.
    static func decode(_ data: Data) -> [String: CodexConfigValue]? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var parser = CodexConfigParser(text)
        return try? parser.document()
    }
}
