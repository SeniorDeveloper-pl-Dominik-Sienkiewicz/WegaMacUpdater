import Testing
@testable import MacUpdaterCore

@Suite("AI item keys")
struct AIToolsItemKeyTests {
    static let plugin = AIToolsPluginIdentity(key: "we:ird%3A@cat:%", scope: .other("team:%"))!

    static let items: [AIToolsItem] = [
        .plugin(plugin, of: .claudeCode),
        .plugin(AIToolsPluginIdentity(key: "a@b", scope: .user)!, of: .codex),
        .skill(name: "review:%25", agent: .codex),
        .skill(name: "shared", agent: nil),
        .agentCLI(.geminiCLI),
        .mcpServer(name: "a:b%c", agent: .cursor, scope: .project),
        .mcpServer(name: "docs", agent: .claudeCode, scope: .local,
                   plugin: AIToolsPluginIdentity(key: "kit@market:x", scope: .local)!),
        .editorExtension(id: "publisher.name", editor: .vsCode, profile: nil),
        .editorExtension(id: "publisher.name", editor: .cursor, profile: "-1a:2b%"),
        .model(name: "llama3.2:latest"),
        .model(name: "hf.co/org/repo:Q4%"),
        .uvTool(name: "mcp-server-git"),
        .geminiExtension(name: "security:100%"),
    ]

    @Test(arguments: items)
    func aKeyReadsBackAsItsItem(item: AIToolsItem) {
        #expect(AIToolsItem(key: item.key) == item)
    }

    @Test(arguments: [
        "c:zoom", "manual:com.example|/Applications/A.app", "ai", "ai:", "ai:plugin", "ai:model", "ai:model:", "ai:uv", "ai:uv:", "ai:gemini-extension:",
        "ai:tool:x", "ai:cli:unknown-agent", "ai:cli:codex:extra", "ai:plugin:claude-code:user:no-catalog",
        "ai:skill:nobody:name", "ai:mcp:codex:user", "ai:model:llama3:latest", "ai:model:100%",
        "ai:extension:vs-code::Upper.Case", "AI:model:x",
    ])
    func aForeignOrDamagedKeyReadsAsNothing(key: String) {
        #expect(AIToolsItem(key: key) == nil)
    }
}
