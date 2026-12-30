import Foundation

/// The folders outside the shared one where the checked version of the Skills CLI looks for an entry of
/// the skill it updates. The list is read from that version, so it changes only with a new trial.
struct SkillCLIFolders: Sendable {
    /// A link to the shared skill stays here; a folder of the same name would be overwritten.
    let linked: [String]
    /// A link to the shared skill would be deleted here.
    let cleared: [String]

    private static let linkedBelowHome = [
        ".adal", ".aider-desk", ".astrbot/data", ".bob", ".clawdbot", ".codeartsdoer", ".codebuddy", ".codemaker",
        ".continue", ".hermes", ".inferencesh", ".kode", ".lingma", ".moltbot", ".moxby", ".neovate", ".ona",
        ".openclaw", ".snowflake/cortex", ".terramind", ".tinycloud", ".trae", ".trae-cn",
    ]
    private static let clearedBelowHome = [
        ".augment", ".autohand", ".cline", ".codeium/windsurf", ".codestudio", ".commandcode", ".config/crush",
        ".config/kimchi/harness", ".copilot", ".cursor", ".deepagents/agent", ".factory", ".firebender", ".forge",
        ".gemini", ".gemini/config", ".grok", ".jazz", ".junie", ".kilo", ".kilocode", ".kiro", ".mcpjam", ".minimax",
        ".mux", ".openhands", ".pi/agent", ".pochi", ".posit/assistant", ".qoder", ".qoder-cn", ".qwen", ".reasonix",
        ".roo", ".rovodev", ".tabnine/agent", ".vibe", ".zcode", ".zencoder",
    ]
    private static let clearedBelowConfig = ["agents", "devin", "goose", "opencode"]

    init(home: String, environment: SkillCLIEnvironment) {
        let config = environment.path("XDG_CONFIG_HOME") ?? home + "/.config"
        let claude = environment.path("CLAUDE_CONFIG_DIR") ?? home + "/.claude"
        let codex = environment.path("CODEX_HOME") ?? home + "/.codex"
        let skills = { (folder: String) in folder + "/skills" }
        linked = ([claude] + Self.linkedBelowHome.map { home + "/" + $0 }).map(skills)
        cleared = ([codex] + Self.clearedBelowHome.map { home + "/" + $0 }
            + Self.clearedBelowConfig.map { config + "/" + $0 }).map(skills)
    }
}
