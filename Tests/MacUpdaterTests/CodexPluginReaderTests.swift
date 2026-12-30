import Foundation
import Testing
@testable import MacUpdaterCore

/// Each test has a home folder of its own, with a Codex folder whose files anyone could have written.
@Suite("Reading the plugins of Codex")
struct CodexPluginReaderTests {
    private static let cache = ".codex/plugins/cache"

    @Test func anInstalledPluginKeepsItsOwnVersionAndAnAvailableOneIsNotInstalled() async throws {
        let home = try CleanupTempHome()
        try Self.marketplace(home, "tools", """
            [plugins."demo@tools"]
            enabled = false
            """, entries: """
            { "name": "demo", "source": { "source": "local", "path": "./plugins/demo" } },
            { "name": "extra", "source": "./plugins/extra" },
            { "name": "blocked", "source": "./plugins/blocked", "policy": { "installation": "NOT_AVAILABLE" } }
            """)
        try home.file("market/plugins/demo/.codex-plugin/plugin.json", text: #"{ "version": "1.3.0" }"#)
        try home.directory("\(Self.cache)/tools/demo/1.2.0")

        let read = try await Self.read(home)

        let demo = try #require(read.plugins.first)
        #expect(read.plugins.count == 1)
        #expect(demo.identity == Self.identity("demo@tools"))
        #expect(demo.state == .installed)
        #expect(demo.installedVersion == "1.2.0")
        #expect(demo.isEnabled == false)
        #expect(demo.comparison == .newer)
        #expect(demo.evidence.offered == .version("1.3.0"))
        #expect(demo.updateRoute == .redirect)
        #expect(read.available == [Self.identity("extra@tools")])
    }

    @Test func aPluginIsInstalledOnlyWithItsKeyAndItsCopy() async throws {
        let home = try CleanupTempHome()
        try Self.config(home, """
            [plugins."gone@tools"]
            [plugins."broken"]
            """)
        try home.directory("\(Self.cache)/account/synced-one/2.0.0")
        try home.file("\(Self.cache)/account/synced-one/.codex-remote-plugin-install.json", text: "{}")
        try home.directory("\(Self.cache)/tools/leftover/1.0.0")

        let read = try await Self.read(home)

        #expect(read.plugins.map(\.identity) == [Self.identity("gone@tools"), Self.identity("synced-one@account")])
        #expect(read.plugins.map(\.state) == [.notDownloaded, .remote])
        #expect(read.plugins.map(\.updateRoute) == [nil, .managedByCodex])
        #expect(read.plugins.map(\.installedVersion) == [nil, "2.0.0"])
        #expect(read.unreadableKeyCount == 1)
    }

    @Test(arguments: [
        (["1.9.0", "1.10.0", "not a version!"], "1.10.0"),
        (["aaa", "bbb"], "bbb"),
        (["9.0.0", "local"], String?.none),
    ])
    func theActiveCopyIsTheOneCodexLoads(directories: [String], version: String?) async throws {
        let home = try CleanupTempHome()
        try Self.config(home, #"[plugins."demo@tools"]"#)
        for directory in directories { try home.directory("\(Self.cache)/tools/demo/\(directory)") }

        let demo = try #require(try await Self.read(home).plugins.first)

        #expect(demo.state == .installed)
        #expect(demo.installedVersion == version)
    }

    @Test func aPluginThatCodexBringsItselfIsMarkedAsItsOwn() async throws {
        let home = try CleanupTempHome()
        try Self.config(home, #"[plugins."browser@openai-bundled"]"#)
        try home.directory("\(Self.cache)/openai-bundled/browser/1.0.0")

        let browser = try #require(try await Self.read(home).plugins.first)

        #expect(browser.isClientManaged)
        #expect(browser.updateRoute == .managedByCodex)
    }

    @Test func theCatalogsCodexSynchronisesAnswerWithoutBeingConfigured() async throws {
        let home = try CleanupTempHome()
        try Self.config(home, """
            [plugins."figma@openai-curated"]
            [plugins."docs@openai-api-curated"]
            """)
        for (file, catalog, plugin) in [
            ("marketplace", "openai-curated", "figma"), ("api_marketplace", "openai-api-curated", "docs"),
        ] {
            try home.file(".codex/.tmp/plugins/.agents/plugins/\(file).json", text: """
                { "name": "\(catalog)", "plugins": [ { "name": "\(plugin)", "source": "./plugins/\(plugin)" } ] }
                """)
            try home.file(".codex/.tmp/plugins/plugins/\(plugin)/.codex-plugin/plugin.json", text: #"{ "version": "2.0.0" }"#)
            try home.directory("\(Self.cache)/\(catalog)/\(plugin)/1.0.0")
        }

        let read = try await Self.read(home)

        #expect(read.plugins.map(\.comparison) == [.newer, .newer])
        #expect(read.plugins.map(\.updateRoute) == [.managedByCodex, .managedByCodex])
        #expect(read.available.isEmpty)
    }

    @Test func whatACatalogCopyCannotTellIsNamedAndNeverGuessed() async throws {
        let home = try CleanupTempHome()
        try Self.config(home, """
            [marketplaces.cloned]
            source_type = "git"
            source = "https://user:secret@example.invalid/tools.git"
            [marketplaces.outside]
            source_type = "local"
            source = "/usr/share"
            [marketplaces.damaged]
            source_type = "local"
            source = "\(home.url("damaged").path)"
            [plugins."branch@cloned"]
            [plugins."packaged@cloned"]
            [plugins."absent@cloned"]
            [plugins."demo@outside"]
            [plugins."demo@damaged"]
            [plugins."demo@nowhere"]
            """)
        try home.file(".codex/.tmp/marketplaces/cloned/.claude-plugin/marketplace.json", text: """
            { "name": "cloned", "plugins": [
                { "name": "branch", "source": { "source": "git", "url": "https://example.invalid/b.git", "sha": "main" } },
                { "name": "packaged", "source": { "source": "npm", "package": "@scope/packaged", "version": "2.0.0" } }
            ] }
            """)
        try home.file("damaged/.agents/plugins/marketplace.json", text: "not json")
        for plugin in ["cloned/packaged", "cloned/absent", "cloned/branch", "outside/demo", "damaged/demo", "nowhere/demo"] {
            try home.directory("\(Self.cache)/\(plugin)/1.0.0")
        }

        let read = try await Self.read(home)

        #expect(read.plugins.map { "\($0.identity.claudeKey)" } == [
            "absent@cloned", "branch@cloned", "demo@damaged", "demo@nowhere", "demo@outside", "packaged@cloned",
        ])
        #expect(read.plugins.map(\.comparison) == [
            .noData(.pluginNotInCatalog), .noData(.catalogStatesNothing), .noData(.catalogDamaged), .noData(.catalogUnknown),
            .noData(.catalogOutsideProfile), .newer,
        ])
        #expect(!"\(read)".contains("secret"))
    }

    @Test func aDamagedConfigurationIsNeverReadAsOneWithoutPlugins() async throws {
        let home = try CleanupTempHome()
        #expect(try await CodexPluginReader(home: home.home).read() == .notFound)

        try Self.config(home, "[plugins.\"demo@tools\"]\nenabled = ")
        #expect(try await CodexPluginReader(home: home.home).read() == .failed(.damagedData))

        try Self.config(home, "")
        try home.directory(Self.cache)
        let cache = home.url(Self.cache).path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: cache)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cache) }
        #expect(try await CodexPluginReader(home: home.home).read() == .failed(.noPermission))
    }

    private static func config(_ home: CleanupTempHome, _ text: String) throws {
        try home.file(".codex/config.toml", text: text)
    }

    /// A local marketplace in `~/market` named `name`, and the rest of the configuration.
    private static func marketplace(_ home: CleanupTempHome, _ name: String, _ rest: String, entries: String) throws {
        try config(home, """
            [marketplaces.\(name)]
            source_type = "local"
            source = "\(home.url("market").path)"
            \(rest)
            """)
        try home.file("market/.agents/plugins/marketplace.json", text: #"{ "name": "\#(name)", "plugins": [\#(entries)] }"#)
    }

    private static func identity(_ key: String) -> AIToolsPluginIdentity? {
        AIToolsPluginIdentity(key: key, scope: .user)
    }

    private static func read(_ home: CleanupTempHome) async throws -> AIToolsCodexPlugins {
        let outcome = try await CodexPluginReader(home: home.home).read()
        guard case .result(let result) = outcome else {
            Issue.record("no result: \(outcome)")
            return AIToolsCodexPlugins(plugins: [], available: [], unreadableKeyCount: 0)
        }
        return result
    }
}
