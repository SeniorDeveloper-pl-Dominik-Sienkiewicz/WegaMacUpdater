import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("MCP servers in the configuration of each client")
struct MCPConfigReaderTests {
    private static let marker = "MARKER-7f3a"

    // MARK: - secrets

    /// Every place of a server's entry that can hold a secret, for a local and a remote server.
    private static let secretServers = """
    {
      "local": {
        "command": "/opt/tools/npx",
        "args": ["-y", "@example/server@1.2.3", "--token", "\(marker)", "https://\(marker)@example.com"],
        "env": { "TOKEN": "\(marker)", "\(marker)": "x" }, "cwd": "/srv/\(marker)", "description": "\(marker)"
      },
      "odd": { "command": "sh -c 'KEY=\(marker) run/\(marker)'", "args": ["\(marker)"] },
      "strange": { "command": "/opt/tools/runner", "args": ["\(marker)", "--key=\(marker)"] },
      "script": { "command": "node", "args": ["\(marker)", "server.js"] },
      "remote": {
        "type": "http", "url": "https://user:\(marker)@mcp.example.com/\(marker)?key=\(marker)#\(marker)",
        "headers": { "Authorization": "Bearer \(marker)" }, "headersHelper": "echo \(marker)",
        "oauth": { "clientSecret": "\(marker)" }
      },
      "slashed": { "type": "http", "url": "https://\(marker)/x@mcp.example.com/" },
      "broken": "\(marker)"
    }
    """

    private static let secretTOML = """
    [mcp_servers.local]
    command = "/opt/tools/npx"
    args = ["-y", "@example/server@1.2.3", "--token", "\(marker)"]
    env = { TOKEN = "\(marker)" }
    cwd = "/srv/\(marker)"
    [mcp_servers.remote]
    url = "https://user:\(marker)@mcp.example.com/\(marker)?key=\(marker)"
    bearer_token = "\(marker)"
    http_headers = { Authorization = "Bearer \(marker)" }
    http_headers_helper = "echo \(marker)"
    [mcp_servers.remote.oauth]
    client_secret = "\(marker)"
    """

    @Test func noSecretOfAConfigurationReachesTheResult() async throws {
        let fixture = try ClaudeProfileFixture("mcp-secrets")
        defer { fixture.tearDown() }
        try fixture.write("{ \"apiKey\": \"\(Self.marker)\", \"mcpServers\": \(Self.secretServers) }", to: ".claude.json")
        try fixture.write("{ \"apiKey\": \"\(Self.marker)\", \"mcpServers\": \(Self.secretServers) }", to: ".gemini/settings.json")
        try fixture.write(Self.secretTOML, to: ".codex/config.toml")

        for reading in await Self.allReadings(fixture) {
            #expect(reading.servers.contains {
                $0.name == "local" && $0.launch == .command(program: "npx", target: "@example/server@1.2.3")
            })
            #expect(reading.servers.contains { $0.name == "remote" && $0.launch == .remote(host: "mcp.example.com") })
            Self.expectNoMarker(in: reading)
        }
    }

    @Test(arguments: [
        "{ \"mcpServers\": { \"a\": { \"command\": \"\(marker)\" }",
        "[1, \"\(marker)\"]",
        "\(marker) = \"\(marker)",
    ])
    func aDamagedFileIsReportedWithoutWhatItHolds(text: String) async throws {
        let fixture = try ClaudeProfileFixture("mcp-damaged-secret")
        defer { fixture.tearDown() }
        for path in [".claude.json", ".gemini/settings.json", ".codex/config.toml"] { try fixture.write(text, to: path) }

        for reading in await Self.allReadings(fixture) {
            #expect(reading.state(of: .user) == .damaged)
            #expect(reading.servers.isEmpty)
            Self.expectNoMarker(in: reading)
        }
    }

    // MARK: - each client

    @Test func claudeCodeKeepsItsScopesApart() async throws {
        let fixture = try ClaudeProfileFixture("mcp-claude")
        defer { fixture.tearDown() }
        let project = fixture.home.appending(path: "work", directoryHint: .isDirectory)
        try fixture.write("""
        { "mcpServers": { "own": { "command": "own-server" } },
          "projects": {
            "\(project.path)": { "mcpServers": { "here": { "command": "here-server" } } },
            "/srv/elsewhere": { "mcpServers": { "elsewhere": { "command": "x" } } }
          } }
        """, to: ".claude.json")
        try fixture.write(#"{ "mcpServers": { "shared": { "type": "sse", "url": "https://a.example.com" } } }"#, to: "work/.mcp.json")
        try fixture.write(
            #"{ "mcpServers": { "ruled": { "command": "ruled-server" } } }"#,
            to: "system/Library/Application Support/ClaudeCode/managed-mcp.json"
        )
        let reader = Self.reader(fixture)

        let reading = await reader.claudeCode(project: project)

        #expect(reading.servers.map(\.name) == ["own", "here", "shared", "ruled"])
        #expect(reading.servers.map(\.scope) == [.user, .local, .project, .managed])
        #expect(reading.servers.allSatisfy { $0.client == .claudeCode && $0.plugin == nil })
        #expect(await reader.claudeCode(project: nil).servers.map(\.name) == ["own", "ruled"], "a project is read only when it is passed")
    }

    @Test func claudeCodePluginsBringTheirServers() async throws {
        let fixture = try ClaudeProfileFixture("mcp-claude-plugins")
        defer { fixture.tearDown() }
        let cache = ".claude/plugins/cache/shop"
        try fixture.write("""
        { "version": 2, "plugins": {
          "alpha@shop": [{ "scope": "user", "installPath": "\(fixture.home.path)/\(cache)/alpha" }],
          "beta@shop": [{ "scope": "user", "installPath": "\(fixture.home.path)/\(cache)/beta" }],
          "gamma@shop": [{ "scope": "user", "installPath": "\(fixture.home.path)/other/gamma" }]
        } }
        """, to: ".claude/plugins/installed_plugins.json")
        try fixture.write(#"{ "mcpServers": { "a": { "command": "${CLAUDE_PLUGIN_ROOT}/bin/a-server" } } }"#, to: "\(cache)/alpha/.mcp.json")
        try fixture.write(#"{ "mcpServers": { "b": { "command": "b-server" } } }"#, to: "\(cache)/alpha/.claude-plugin/plugin.json")
        try fixture.write(#"{ "mcpServers": "./servers.json" }"#, to: "\(cache)/beta/.claude-plugin/plugin.json")
        try fixture.write(#"{ "mcpServers": { "c": { "command": "c-server" } } }"#, to: "other/gamma/.mcp.json")
        let alpha = try #require(AIToolsPluginIdentity(key: "alpha@shop", scope: .user))
        let beta = try #require(AIToolsPluginIdentity(key: "beta@shop", scope: .user))
        let gamma = try #require(AIToolsPluginIdentity(key: "gamma@shop", scope: .user))

        let reading = await Self.reader(fixture).claudeCode(project: nil)

        #expect(reading.servers == [
            AIToolsMCPServer(name: "a", client: .claudeCode, scope: .user, plugin: alpha, launch: .command(program: "a-server", target: nil)),
            AIToolsMCPServer(name: "b", client: .claudeCode, scope: .user, plugin: alpha, launch: .command(program: "b-server", target: nil)),
        ])
        #expect(reading.state(of: .pluginList) == .read)
        #expect(reading.state(of: .pluginManifest(beta)) == .incomplete, "servers named by a path are not guessed")
        #expect(reading.state(of: .pluginServers(gamma)) == .outside)
    }

    @Test func aPluginOfAProjectLeavesTheListIncomplete() async throws {
        let fixture = try ClaudeProfileFixture("mcp-claude-project-plugin")
        defer { fixture.tearDown() }
        try fixture.write(
            #"{ "version": 2, "plugins": { "alpha@shop": [{ "scope": "project", "installPath": "/x" }] } }"#,
            to: ".claude/plugins/installed_plugins.json"
        )

        #expect(await Self.reader(fixture).claudeCode(project: nil).state(of: .pluginList) == .incomplete)
    }

    @Test func codexReadsItsTablesAndTheFoldersOfItsPlugins() async throws {
        let fixture = try ClaudeProfileFixture("mcp-codex")
        defer { fixture.tearDown() }
        let project = fixture.home.appending(path: "work", directoryHint: .isDirectory)
        try fixture.write("""
        [mcp_servers.off]
        command = "uvx"
        args = ["--from", "tool[extra]==1.2.3", "serve"]
        enabled = false
        [mcp_servers.both]
        command = "x"
        url = "https://a.example.com"
        """, to: ".codex/config.toml")
        try fixture.write("[mcp_servers.near]\nurl = \"https://near.example.com/mcp\"\n", to: "work/.codex/config.toml")
        try fixture.write("[mcp_servers.ruled]\ncommand = \"ruled\"\n", to: "system/etc/codex/config.toml")
        let cache = ".codex/plugins/cache/shop"
        try fixture.write(#"{ "bare": { "type": "streamable_http", "url": "https://b.example.com" } }"#, to: "\(cache)/alpha/1.0.0/.mcp.json")
        try fixture.write(#"{ "mcpServers": "./.mcp.json" }"#, to: "\(cache)/alpha/1.0.0/.codex-plugin/plugin.json")
        let alpha = try #require(AIToolsPluginIdentity(key: "alpha@shop", scope: .user))

        let reading = await Self.reader(fixture).codex(
            project: project,
            plugins: [MCPConfigPlugin(identity: alpha, folder: "\(fixture.home.path)/\(cache)/alpha/1.0.0")]
        )

        #expect(reading.servers == [
            AIToolsMCPServer(name: "both", client: .codex, scope: .user, plugin: nil, launch: nil),
            AIToolsMCPServer(name: "off", client: .codex, scope: .user, plugin: nil, launch: .command(program: "uvx", target: "tool[extra]==1.2.3")),
            AIToolsMCPServer(name: "near", client: .codex, scope: .project, plugin: nil, launch: .remote(host: "near.example.com")),
            AIToolsMCPServer(name: "ruled", client: .codex, scope: .managed, plugin: nil, launch: .command(program: "ruled", target: nil),
                             programPlace: AIToolsMCPProgramPlace(command: "ruled", hasOwnSearchPath: false)),
            AIToolsMCPServer(name: "bare", client: .codex, scope: .user, plugin: alpha, launch: .remote(host: "b.example.com")),
        ])
        #expect(reading.files.allSatisfy { $0.state == .read })
    }

    @Test func geminiReadsItsSettingsAndSaysThatExtensionsBringMore() async throws {
        let fixture = try ClaudeProfileFixture("mcp-gemini")
        defer { fixture.tearDown() }
        let project = fixture.home.appending(path: "work", directoryHint: .isDirectory)
        let system = "system/Library/Application Support/GeminiCli"
        try fixture.write("""
        { // a comment is allowed here
          "mcpServers": { "own": { "httpUrl": "https://a.example.com/mcp", "command": "ignored" } } }
        """, to: ".gemini/settings.json")
        try fixture.write(#"{ "mcpServers": { "near": { "command": "near" } } }"#, to: "work/.gemini/settings.json")
        try fixture.write(#"{ "mcpServers": { "first": { "command": "first" } } }"#, to: "\(system)/system-defaults.json")
        try fixture.write(#"{ "mcpServers": { "ruled": { "command": "ruled" } } }"#, to: "\(system)/settings.json")
        try fixture.write(#"{ "mcpServers": { "foreign": { "command": "foreign" } } }"#, to: ".gemini/config/mcp_config.json")
        let reader = Self.reader(fixture)

        let reading = await reader.geminiCLI(project: project)

        #expect(reading.servers.map(\.name) == ["own", "near", "first", "ruled"])
        #expect(reading.servers.map(\.scope) == [.user, .project, .managed, .managed])
        #expect(reading.servers.first?.launch == .remote(host: "a.example.com"))
        #expect(reading.state(of: .extensions) == .missing)

        try fixture.write(#"{ "name": "plain" }"#, to: ".gemini/extensions/plain/gemini-extension.json")
        #expect(await reader.geminiCLI(project: nil).state(of: .extensions) == .read)
        try fixture.write(#"{ "mcpServers": { "e": { "command": "e" } } }"#, to: ".gemini/extensions/more/gemini-extension.json")
        #expect(await reader.geminiCLI(project: nil).state(of: .extensions) == .incomplete)
    }

    @Test(arguments: [
        (#"{ "mcpServers": { "l": { "command": "l" } } }"#, "linked", MCPConfigState.incomplete),
        (#"{ "name": "plain" }"#, "linked", .read),
        (#"{ "name": "plain" }"#, "gone", .incomplete),
    ])
    func geminiLooksForALinkedExtensionsServersInTheFolderItNames(
        manifest: String, folder: String, state: MCPConfigState
    ) async throws {
        let fixture = try ClaudeProfileFixture("mcp-gemini-link")
        defer { fixture.tearDown() }
        try fixture.write(manifest, to: "dev/linked/gemini-extension.json")
        let source = fixture.home.appending(path: "dev/\(folder)").path
        try fixture.write(
            #"{ "type": "link", "source": "\#(source)" }"#,
            to: ".gemini/extensions/linked/.gemini-extension-install.json"
        )

        #expect(await Self.reader(fixture).geminiCLI(project: nil).state(of: .extensions) == state)
    }

    @Test func geminiDoesNotFollowALinkedExtensionIntoAProtectedPlace() async throws {
        let fixture = try ClaudeProfileFixture("mcp-gemini-protected")
        defer { fixture.tearDown() }
        try fixture.write(#"{ "name": "plain" }"#, to: "Documents/linked/gemini-extension.json")
        try fixture.write(
            #"{ "type": "link", "source": "\#(fixture.home.appending(path: "Documents/linked").path)" }"#,
            to: ".gemini/extensions/linked/.gemini-extension-install.json"
        )

        #expect(await Self.reader(fixture).geminiCLI(project: nil).state(of: .extensions) == .incomplete)
    }

    @Test func geminiDoesNotFollowALinkedExtensionOutOfTheHomeFolder() async throws {
        let fixture = try ClaudeProfileFixture("mcp-gemini-outside")
        defer { fixture.tearDown() }
        try fixture.write(
            #"{ "type": "link", "source": "/private/etc" }"#,
            to: ".gemini/extensions/linked/.gemini-extension-install.json"
        )

        #expect(await Self.reader(fixture).geminiCLI(project: nil).state(of: .extensions) == .incomplete)
    }

    // MARK: - failures

    @Test func oneDamagedFileLeavesTheOthersAndIsNotWritten() async throws {
        let fixture = try ClaudeProfileFixture("mcp-damaged")
        defer { fixture.tearDown() }
        let damaged = "[mcp_servers.a\ncommand = "
        try fixture.write(damaged, to: ".codex/config.toml")
        try fixture.write("[mcp_servers.ruled]\ncommand = \"ruled\"\n", to: "system/etc/codex/config.toml")
        try fixture.write(#"{ "mcpServers": { "own": { "command": "own" } } }"#, to: ".claude.json")

        let codex = await Self.reader(fixture).codex(project: nil, plugins: [])
        let claude = await Self.reader(fixture).claudeCode(project: nil)

        #expect(codex.state(of: .user) == .damaged)
        #expect(codex.servers.map(\.name) == ["ruled"])
        #expect(claude.servers.map(\.name) == ["own"])
        #expect(try String(contentsOf: fixture.home.appending(path: ".codex/config.toml"), encoding: .utf8) == damaged)
    }

    @Test func aMissingFileAndOneWithoutServersAreToldApart() async throws {
        let fixture = try ClaudeProfileFixture("mcp-empty")
        defer { fixture.tearDown() }
        try fixture.write("model = \"x\"\n", to: ".codex/config.toml")

        #expect(await Self.reader(fixture).codex(project: nil, plugins: []).state(of: .user) == .read)
        #expect(await Self.reader(fixture).claudeCode(project: nil).state(of: .user) == .missing)
    }

    @Test(arguments: [#"{ "mcpServers": ["a"] }"#, #"{ "mcpServers": { "/srv/private/name": { "command": "a" } } }"#])
    func aPartInAnUnknownFormMakesTheFileIncomplete(text: String) async throws {
        let fixture = try ClaudeProfileFixture("mcp-incomplete")
        defer { fixture.tearDown() }
        try fixture.write(text, to: ".claude.json")

        let reading = await Self.reader(fixture).claudeCode(project: nil)

        #expect(reading.state(of: .user) == .incomplete)
        #expect(reading.servers.isEmpty)
    }

    @Test func aLinkOutOfTheProjectIsNotFollowed() async throws {
        let fixture = try ClaudeProfileFixture("mcp-link")
        defer { fixture.tearDown() }
        let project = fixture.home.appending(path: "work", directoryHint: .isDirectory)
        try fixture.write(#"{ "mcpServers": { "a": { "command": "a" } } }"#, to: "private.json")
        try fixture.write("", to: "work/readme")
        try FileManager.default.createSymbolicLink(
            at: project.appending(path: ".mcp.json"),
            withDestinationURL: fixture.home.appending(path: "private.json")
        )

        let reading = await Self.reader(fixture).claudeCode(project: project)

        #expect(reading.state(of: .project) == .outside)
        #expect(reading.servers.isEmpty)
    }

    // MARK: - helpers

    private static func reader(_ fixture: ClaudeProfileFixture) -> MCPConfigReader {
        MCPConfigReader(home: fixture.home, system: fixture.home.appending(path: "system", directoryHint: .isDirectory))
    }

    private static func allReadings(_ fixture: ClaudeProfileFixture) async -> [MCPConfigReading] {
        let reader = reader(fixture)
        return [
            await reader.claudeCode(project: nil),
            await reader.codex(project: nil, plugins: []),
            await reader.geminiCLI(project: nil),
        ]
    }

    private static func expectNoMarker(in reading: MCPConfigReading, sourceLocation: SourceLocation = #_sourceLocation) {
        var dumped = ""
        dump(reading, to: &dumped)
        for text in [String(describing: reading), String(reflecting: reading), dumped] {
            #expect(!text.contains(marker), sourceLocation: sourceLocation)
        }
    }
}

private extension MCPConfigReading {
    func state(of place: MCPConfigPlace) -> MCPConfigState? {
        files.first { $0.place == place }?.state
    }
}
