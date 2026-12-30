import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Page of MCP servers")
struct AIToolsMCPSourceTests {
    private static let marker = "MARKER-7f3a"

    @Test func everyKindOfServerSaysWhyItIsOrIsNotUpdated() async throws {
        let fixture = try ClaudeProfileFixture("mcp-page")
        defer { fixture.tearDown() }
        let command = try Self.installNpm("docs-server", in: fixture)
        try fixture.write("""
        { "mcpServers": {
          "a-linked": { "command": "\(command)" },
          "b-pinned": { "command": "npx", "args": ["-y", "docs-server@1.2.3"] },
          "c-open": { "command": "npx", "args": ["-y", "docs-server"] },
          "d-remote": { "type": "http", "url": "https://mcp.example.com/private?key=x" },
          "e-script": { "command": "node", "args": ["server.js"] },
          "f-unknown": { "command": "docs-server" },
          "g-hidden": { "command": "docker", "args": ["run", "image"] }
        } }
        """, to: ".claude.json")

        let entries = await Self.page(fixture).groups.first?.entries ?? []

        #expect(entries.map(\.action) == [.showUpdate(key: "n:docs-server"), nil, nil, nil, nil, nil, nil])
        #expect(Set(entries.map(\.explanation)).count == entries.count)
        #expect(entries.map(\.version) == [nil, "1.2.3", nil, nil, nil, nil, nil])
        #expect(entries.first { $0.name == "d-remote" }?.rows.contains { $0.value == "mcp.example.com" } == true)
    }

    @Test func serversAreGroupedByClientAndAPluginsServerLeadsToItsPlugin() async throws {
        let fixture = try ClaudeProfileFixture("mcp-page-plugins")
        defer { fixture.tearDown() }
        let claude = ".claude/plugins/cache/shop/alpha"
        try fixture.write("""
        { "version": 2, "plugins": { "alpha@shop": [{ "scope": "user", "installPath": "\(fixture.home.path)/\(claude)" }] } }
        """, to: ".claude/plugins/installed_plugins.json")
        // The plugin names the same server in both of its files.
        let server = #"{ "mcpServers": { "a": { "command": "a-server" } } }"#
        try fixture.write(server, to: "\(claude)/.mcp.json")
        try fixture.write(server, to: "\(claude)/.claude-plugin/plugin.json")
        try fixture.write("[plugins.\"beta@shop\"]\nenabled = true\n", to: ".codex/config.toml")
        try fixture.write(server, to: ".codex/plugins/cache/shop/beta/1.0.0/.mcp.json")
        try fixture.write(#"{ "mcpServers": { "own": { "httpUrl": "https://a.example.com" } } }"#, to: ".gemini/settings.json")
        let alpha = try #require(AIToolsPluginIdentity(key: "alpha@shop", scope: .user))

        let page = await Self.page(fixture)

        #expect(page.groups.map(\.title) == ["Claude Code", "Codex", "Gemini CLI"])
        #expect(page.groups.map { $0.entries.map(\.action) } == [[.showPlugin(alpha), .showPlugin(alpha)], [nil], [nil]])
        #expect(page.groups.last?.entries.map(\.name) == ["own"])
        let ids = page.groups.flatMap(\.entries).map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(page.groups[1].entries.first?.explanation.contains("beta") == true)
    }

    @Test func aFileThatCannotBeReadIsANoteAndNeverZeroServers() async throws {
        let fixture = try ClaudeProfileFixture("mcp-page-damaged")
        defer { fixture.tearDown() }
        let empty = await Self.page(fixture)
        try fixture.write("{ \"mcpServers\": \(Self.marker)", to: ".claude.json")
        try fixture.write("[plugins\n\(Self.marker)", to: ".codex/config.toml")

        let page = await Self.page(fixture)

        #expect(empty.summary == trp("%@ serwerów", 0))
        #expect(page.summary == tr("Nie wiem, ile masz serwerów MCP"))
        #expect(page.groups.isEmpty)
        #expect(page.notes.filter { $0.hasPrefix("Claude Code:") }.count == 1)
        #expect(page.notes.filter { $0.hasPrefix("Codex:") }.count == 2, "the servers and the plugins")
        #expect(!Self.text(of: page).contains(Self.marker))
    }

    @Test func noSecretOrFolderReachesThePageInEitherLanguageAndNoFileChanges() async throws {
        let fixture = try ClaudeProfileFixture("mcp-page-secrets")
        defer { fixture.tearDown() }
        let marker = Self.marker
        let command = try Self.installNpm("docs-server", in: fixture, prefix: marker)
        let servers = """
        { "mcpServers": {
          "linked": { "command": "\(command)", "args": ["\(marker)"], "env": { "TOKEN": "\(marker)", "PATH": "\(marker)" } },
          "missing": { "command": "/srv/\(marker)/server", "args": ["--key=\(marker)"] },
          "fetched": { "command": "npx", "args": ["-y", "docs-server@1.2.3", "--token", "\(marker)"] },
          "remote": { "type": "http", "url": "https://user:\(marker)@mcp.example.com/\(marker)?key=\(marker)",
                      "headers": { "Authorization": "Bearer \(marker)" } },
          "https://\(marker)@example.com": { "command": "server" }
        } }
        """
        try fixture.write(servers, to: ".claude.json")
        try fixture.write(servers, to: ".gemini/settings.json")
        try fixture.write("""
        [mcp_servers.linked]
        command = "\(command)"
        args = ["\(marker)"]
        env = { TOKEN = "\(marker)" }
        [mcp_servers.remote]
        url = "https://user:\(marker)@mcp.example.com/\(marker)"
        http_headers = { Authorization = "Bearer \(marker)" }
        """, to: ".codex/config.toml")
        let before = fixture.fingerprint()

        let reading = await Self.source(fixture, npmPrefix: marker).read()

        for language in [AppLanguage.pl, .en] {
            let page = withLanguage(language) { reading.page() }
            #expect(page.groups.map(\.entries.count) == [4, 2, 4])
            #expect(page.groups.allSatisfy { $0.entries.contains { $0.action == .showUpdate(key: "n:docs-server") } })
            #expect(!Self.text(of: page).contains(marker))
            #expect(!Self.text(of: page).contains(fixture.home.path))
        }
        #expect(!Self.text(of: reading).contains(marker))
        #expect(fixture.fingerprint() == before)
    }

    @Test func twoClientsOfOnePackageShareOneOperationThatNamesBoth() throws {
        let uv = AIToolsMCPPackage.uvTool("docs-tool"), npm = AIToolsMCPPackage.npm("notes-server")
        let page = withLanguage(.pl) {
            AIToolsMCPText.page([
                Self.client(.claudeCode, [("docs", uv), ("notes", npm), ("lost", nil)]),
                Self.client(.codex, [("search", uv), ("notes", npm)]),
            ], areCodexPluginsRead: true)
        }
        let entries = page.groups.flatMap(\.entries)
        let actions = entries.map(\.action)

        let uvAction = AIToolsSourceAction.change(.update(.uvTool(name: "docs-tool")))
        #expect(actions == [uvAction, .showUpdate(key: "n:notes-server"), nil, uvAction, .showUpdate(key: "n:notes-server")])
        for entry in entries where entry.action == uvAction {
            #expect(entry.explanation.contains("docs (Claude Code), search (Codex)"))
        }
        for entry in entries where entry.name == "notes" {
            #expect(entry.explanation.contains("notes (Claude Code), notes (Codex)"))
        }
        #expect(entries.allSatisfy { $0.item == nil }, "a rule of the package stays with its own row")
        #expect(page.summary == withLanguage(.pl) { trp("%@ serwerów", 5) })
    }

    // MARK: - helpers

    private static func client(
        _ client: AIToolsAgent, _ servers: [(name: String, package: AIToolsMCPPackage?)]
    ) -> AIToolsMCPClientServers {
        AIToolsMCPClientServers(client: client, files: [], servers: servers.map { name, package in
            .init(
                server: AIToolsMCPServer(
                    name: name, client: client, scope: .user, plugin: nil, launch: .command(program: "docs-server", target: nil)
                ),
                link: package.map(AIToolsMCPPackageLink.package) ?? AIToolsMCPPackageLink.none(.programMissing)
            )
        })
    }

    private static func installNpm(_ name: String, in fixture: ClaudeProfileFixture, prefix: String = "npm") throws -> String {
        let folder = "\(prefix)/lib/node_modules/\(name)"
        try fixture.write("#!/bin/sh\n", to: "\(folder)/cli")
        try fixture.setPermissions(0o755, at: "\(folder)/cli")
        try fixture.write("{ \"name\": \"\(name)\", \"bin\": \"cli\" }", to: "\(folder)/package.json")
        try fixture.link("\(prefix)/bin/\(name)", to: fixture.home.appending(path: "\(folder)/cli"))
        return fixture.home.appending(path: "\(prefix)/bin/\(name)").path
    }

    private static func source(_ fixture: ClaudeProfileFixture, npmPrefix: String = "npm") -> AIToolsMCPSource {
        let home = fixture.home
        let configuration = MCPConfigReader(home: home, system: home.appending(path: "system", directoryHint: .isDirectory))
        return AIToolsMCPSource(home: home, configuration: configuration) {
            MCPPackageLinker(home: home, brewPrefix: nil, npmPrefix: home.appending(path: npmPrefix), searchPath: nil)
        }
    }

    private static func page(_ fixture: ClaudeProfileFixture) async -> AIToolsSourcePage {
        await source(fixture).read().page()
    }

    private static func text(of value: Any) -> String {
        var dumped = ""
        dump(value, to: &dumped)
        return dumped + String(reflecting: value)
    }
}
