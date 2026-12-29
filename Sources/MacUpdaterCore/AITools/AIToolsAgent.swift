/// A program on this Mac that uses plugins, skills or MCP servers. The raw value is saved in rules
/// and history, so it never changes.
public enum AIToolsAgent: String, CaseIterable, Hashable, Sendable, Codable {
    case claudeCode = "claude-code"
    case claudeDesktop = "claude-desktop"
    case codex
    case copilot
    case cursor
    case geminiCLI = "gemini-cli"
    case vsCode = "vs-code"
}
