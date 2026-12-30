import MacUpdaterCore
import Testing

@Suite("Keys of AI tool items in rules and history")
struct AIToolsItemTests {

    /// The texts are saved, so a change here loses the user's rules.
    @Test func savedKeysKeepTheirForm() {
        let rows: [(item: AIToolsItem, key: String)] = [
            (.plugin(AIToolsPlanSamples.identity(), of: .claudeCode), "ai:plugin:claude-code:user:formatter@sample-tools"),
            (.plugin(AIToolsPlanSamples.identity(), of: .codex), "ai:plugin:codex:user:formatter@sample-tools"),
            (.skill(name: "review", agent: nil), "ai:skill:shared:review"),
            (.skill(name: "review", agent: .cursor), "ai:skill:cursor:review"),
            (.agentCLI(.geminiCLI), "ai:cli:gemini-cli"),
            (.mcpServer(name: "docs", agent: .codex, scope: .user), "ai:mcp:codex:user:docs"),
            (.editorExtension(id: "Vendor.Tool", editor: .vsCode, profile: nil), "ai:extension:vs-code::vendor.tool"),
            (.editorExtension(id: "Vendor.Tool", editor: .vsCode, profile: "work"), "ai:extension:vs-code:work:vendor.tool"),
            (.model(name: "sample:7b"), "ai:model:sample%3A7b"),
        ]
        for row in rows {
            #expect(row.item.key == row.key)
        }
    }

    @Test func differentItemsNeverShareAKey() {
        let items: [AIToolsItem] = [
            .plugin(AIToolsPlanSamples.identity("b:c@d", scope: .other("a")), of: .codex),
            .plugin(AIToolsPlanSamples.identity("c@d", scope: .other("a:b")), of: .codex),
            .mcpServer(name: "docs", agent: .codex, scope: .user),
            .mcpServer(name: "docs", agent: .codex, scope: .project),
            .mcpServer(name: "docs", agent: .codex, scope: .user, plugin: AIToolsPlanSamples.identity("one@tools")),
            .mcpServer(name: "docs", agent: .codex, scope: .user, plugin: AIToolsPlanSamples.identity("two@tools")),
            .editorExtension(id: "vendor.tool", editor: .vsCode, profile: nil),
            .editorExtension(id: "vendor.tool", editor: .vsCode, profile: "work"),
            .editorExtension(id: "vendor.tool", editor: .cursor, profile: nil),
            .model(name: "a:b"),
            .model(name: "a%3Ab"),
        ]
        #expect(Set(items.map(\.key)).count == items.count)
    }
}
