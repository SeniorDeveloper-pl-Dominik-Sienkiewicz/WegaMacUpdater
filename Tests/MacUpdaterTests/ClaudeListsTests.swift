import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport

@Suite("Claude Code lists of installs, catalogs and settings")
struct ClaudeListsTests {

    // MARK: - installs

    @Test func onlyUserInstallsBecomeEntriesAndEveryOtherInstallIsCountedOnce() throws {
        let cases: [(scopes: [String], then: (counted: [AIToolsScope], projectsOnly: Bool))] = [
            (["user"], ([], true)),
            (["user", "project", "local"], ([.project, .local], true)),
            (["project", "project"], ([.project, .project], true)),
            (["user", "project", "managed"], ([.project, .managed], false)),
            (["local", "synced"], ([.local, .other("synced")], false)),
        ]
        for row in cases {
            let installs = row.scopes
                .map { "{ \"scope\": \"\($0)\", \"projectPath\": \"/srv/example/secret-site\" }" }
                .joined(separator: ",")
            let list = try Self.installs("\"tool@alpha\": [\(installs)]")
            #expect(list.entries.count == row.scopes.count { $0 == "user" }, "\(row.scopes)")
            #expect(list.otherScopes == row.then.counted, "\(row.scopes)")
            #expect(list.otherScopesAreProjectsOnly == row.then.projectsOnly, "\(row.scopes)")
            #expect(!String(reflecting: list).contains("secret-site"), "\(row.scopes)")
        }

        let sample = try PackageSourceLocator.read("Tests/MacUpdaterTests/Fixtures/claude-installed-plugins.json")
        let list = try ClaudeInstalledPlugins.decode(Data(sample.utf8))
        #expect(list.entries.map(\.id) == ["formatter", "notes", "reviewer"].map { Self.id("\($0)@sample-tools") })
        let formatter = try #require(list.entries.first)
        #expect(formatter.facts.version == "1.9.0")
        #expect(formatter.facts.revision == "9b2e6c4a1f08d3b7a5c2e9014d6f8b3a7c1e5d20")
        #expect(formatter.installPath == "__PROFILE__/plugins/cache/sample-tools/formatter/1.9.0")
        #expect(list.otherScopes == [.project])
    }

    @Test func oneDamagedEntryBecomesAnIncompleteOneAndLeavesTheGoodOnes() throws {
        let good = "\"good@alpha\": [{ \"scope\": \"user\", \"version\": \"1.0.0\" }]"
        let cases: [(key: String, value: String)] = [
            ("lost", "[{ \"scope\": \"user\" }]"),
            ("lost", "[{ \"scope\": \"project\" }]"),
            ("@alpha", "[{ \"scope\": \"user\" }]"),
            ("lost@", "[{ \"scope\": \"local\" }]"),
            ("lost@alpha", "[{ \"version\": \"1.0.0\" }]"),
            ("lost@alpha", "[{ \"scope\": 3 }]"),
            ("lost@alpha", "[{ \"scope\": null }]"),
            ("lost@alpha", "[{ \"scope\": \"\" }]"),
            ("lost@alpha", "[\"user\"]"),
            ("lost@alpha", "[null]"),
            ("lost@alpha", "{ \"scope\": \"user\" }"),
            ("lost@alpha", "7"),
        ]
        for row in cases {
            let list = try Self.installs("\(good), \"\(row.key)\": \(row.value)")
            let ids = list.entries.map(\.id)
            #expect(ids.contains(Self.id("good@alpha")), "\(row)")
            let texts = ids.compactMap { id -> String? in
                if case .incomplete(let text, _) = id { text } else { nil }
            }
            #expect(texts == [row.key], "\(row)")
            #expect(ids.count == 2, "\(row)")
            #expect(list.otherScopes.isEmpty, "\(row)")
        }

        let twice = try Self.installs("\"lost\": [7, 7]")
        #expect(twice.entries.count == 2)
        #expect(Set(twice.entries.map(\.id)).count == 2)

        let mixed = try Self.installs(
            "\"tool@alpha\": [null, { \"scope\": \"user\", \"version\": 5, \"installPath\": [] }]"
        )
        #expect(mixed.entries.count == 2)
        #expect(mixed.entries.last?.id == Self.id("tool@alpha"))
        #expect(mixed.entries.last?.facts.version == nil)
        #expect(mixed.entries.last?.installPath == nil)
    }

    private struct PathKey {
        let key: String
        let scope: String
        let kept: String
    }

    @Test func aKeyThatHoldsAPathIsKeptWithoutThePath() throws {
        let cases = [
            PathKey(key: "/Users/anna/dev/tool", scope: "user", kept: "tool"),
            PathKey(key: "/Users/anna/dev/tool@alpha", scope: "user", kept: "tool@alpha"),
            PathKey(key: "/Users/anna@home/tool", scope: "user", kept: "tool"),
            PathKey(key: "~/dev/tool@alpha", scope: "project", kept: "tool@alpha"),
            PathKey(key: "file:///Users/anna/tool", scope: "local", kept: "tool"),
            PathKey(key: "tool@/Users/anna/dev", scope: "user", kept: "tool@"),
            PathKey(key: "tool@/Users/anna/dev@alpha", scope: "user", kept: "tool@"),
            PathKey(key: "tool@/Users/anna@/Users/eve", scope: "managed", kept: "tool@"),
            PathKey(key: "@scope/tool", scope: "user", kept: "@scope/tool"),
        ]
        for row in cases {
            for scope in ["\"scope\": \"\(row.scope)\"", ""] {
                let list = try Self.installs("\"\(row.key)\": [{ \(scope) }]")
                #expect(list.entries.map(\.id) == [.incomplete(text: row.kept, position: 0)], "\(row.key) \(scope)")
                #expect(list.otherScopes.isEmpty, "\(row.key)")
            }
        }
    }

    @Test func aCatalogNamedByAPathIsLeftOutAndTheOthersStay() throws {
        let list = try Self.catalogs("""
        "/Users/anna/tools": {}, "~/tools": {}, "FILE:tools": {}, "@scope/tools": {}, "tools": {}
        """)

        #expect(list.entries.map(\.name) == ["@scope/tools", "tools"])
        #expect(list.known.map(\.name) == ["@scope/tools", "tools"])
    }

    @Test func sameNameInTwoCatalogsGivesTwoIdentitiesAndUnknownThingsChangeNothing() throws {
        let data = Data("""
        { "version": 2, "later": { "field": true }, "plugins": {
            "shared@beta": [{ "scope": "user", "later": [1] }],
            "shared@alpha": [{ "scope": "user" }, { "scope": "galaxy", "later": null }]
        } }
        """.utf8)

        let list = try ClaudeInstalledPlugins.decode(data)

        #expect(list.entries.map(\.id) == [Self.id("shared@alpha"), Self.id("shared@beta")])
        #expect(list.otherScopes == [.other("galaxy")])
    }

    @Test func onlyADamagedFrameIsDamagedData() throws {
        let damaged = [
            "", "not json", "{ \"version\": 2, \"plugins\": {", "[]", "null", "2",
            "{ \"plugins\": {} }",
            "{ \"version\": 1, \"plugins\": {} }",
            "{ \"version\": 3, \"plugins\": {} }",
            "{ \"version\": \"2\", \"plugins\": {} }",
            "{ \"version\": 2 }",
            "{ \"version\": 2, \"plugins\": [] }",
            "{ \"version\": 2, \"plugins\": null }",
        ]
        for text in damaged {
            #expect(throws: AIToolsCheckFailure.damagedData, "\(text)") {
                try ClaudeInstalledPlugins.decode(Data(text.utf8))
            }
        }

        for plugins in ["", "\"tool@alpha\": [{ \"scope\": \"project\" }]", "\"tool@alpha\": []"] {
            #expect(try Self.installs(plugins).entries.isEmpty, "\(plugins)")
        }
    }

    // MARK: - catalogs

    @Test func oneDamagedCatalogAffectsOnlyItself() throws {
        for text in ["", "not json", "[]", "null", "\"alpha\""] {
            #expect(ClaudeKnownCatalogs.decode(Data(text.utf8)) == nil, "\(text)")
        }
        #expect(ClaudeKnownCatalogs.decode(Data("{}".utf8))?.entries.isEmpty == true)

        let list = try Self.catalogs("""
        "good": { "source": { "source": "github", "repo": "example/good" }, "installLocation": "/srv/example/good",
                  "lastUpdated": "2026-12-11T00:00:00.000Z", "autoUpdate": false, "later": 1 },
        "broken": "not an object",
        "typed": { "source": 5, "installLocation": true, "lastUpdated": "yesterday", "autoUpdate": 1 },
        "plain": { "lastUpdated": "2026-12-11T00:00:00Z", "autoUpdate": "true" }
        """)

        #expect(list.entries.map(\.name) == ["broken", "good", "plain", "typed"])
        let day = Date(timeIntervalSince1970: 1_796_947_200)
        let good = try #require(list.entries.first { $0.name == "good" })
        #expect(good.kind == .git)
        #expect(good.source == "github.com/example/good")
        #expect(good.folderPath == "/srv/example/good")
        #expect(good.copiedAt == day)
        #expect(good.autoUpdate == false)
        for name in ["broken", "typed"] {
            let entry = try #require(list.entries.first { $0.name == name })
            #expect(entry.kind == .other, "\(name)")
            #expect(entry.source == nil, "\(name)")
            #expect(entry.folderPath == nil, "\(name)")
            #expect(entry.copiedAt == nil, "\(name)")
            #expect(entry.autoUpdate == nil, "\(name)")
        }
        let plain = try #require(list.entries.first { $0.name == "plain" })
        #expect(plain.copiedAt == day)
        #expect(plain.autoUpdate == nil)
    }

    @Test func displayedSourceIsHostAndPathOrNothing() throws {
        let addresses: [(address: String, shown: String?)] = [
            ("https://git.example.com/sample/tools.git", "git.example.com/sample/tools"),
            ("https://alice:hunter2@git.example.com/sample/tools.git?token=s3cret#frag", "git.example.com/sample/tools"),
            ("HTTPS://alice:hunter2@git.example.com/sample/tools.GIT/", "git.example.com/sample/tools"),
            ("https://alice:hu@nter2@git.example.com/sample/tools", "git.example.com/sample/tools"),
            ("https://alice%40mail:hu%2Fnter2@git.example.com/sample/tools", "git.example.com/sample/tools"),
            ("ssh://alice@git.example.com:2222/sample/tools.git", "git.example.com/sample/tools"),
            ("Ssh://git.example.com/sample/tools", "git.example.com/sample/tools"),
            ("git://git.example.com/sample/tools.git", "git.example.com/sample/tools"),
            ("http://[2001:db8::1]:8080/tools.git", "[2001:db8::1]/tools"),
            ("https://dev.example.com/org/My%20Project/_git/tools", "dev.example.com/org/My%20Project/_git/tools"),
            ("https://git.example.com", "git.example.com"),
            ("git@git.example.com:sample/tools.git", "git.example.com/sample/tools"),
            ("alice@git.example.com:/srv/tools", "git.example.com/srv/tools"),
            // An `@` after the host can be the end of a password that holds `/`, `?` or `#`.
            ("https://git.example.com/sample@v2/tools", nil),
            ("https://alice:12/hunter2@git.example.com/tools", nil),
            ("https://alice:12?hunter2@git.example.com/tools", nil),
            ("https://alice:12#hunter2@git.example.com/tools", nil),
            ("https://s3cret/tail@git.example.com/tools", nil),
            ("https://alice:hunter2/x@git.example.com/tools", nil),
            ("https://alice%3Ahunter2%40git.example.com/tools", nil),
            ("https://git.example.com/tools%3Ftoken%3Ds3cret", nil),
            ("https://git.example.com/tools;token=s3cret", nil),
            ("https://git.example.com/tools&token=s3cret", nil),
            ("ssh://git.example.com/~alice/tools", nil),
            ("alice:hunter2@git.example.com:sample/tools", nil),
            ("git@git.example.com:sample/tools@s3cret", nil),
            ("file:///Users/alice/tools", nil),
            ("/Users/alice/tools", nil),
            ("/Users/alice@laptop:tools", nil),
            ("../tools", nil),
            ("token:s3cret", nil),
            ("https:///tools", nil),
            ("https://git.example.com/tools\nhunter2", nil),
            ("", nil),
        ]
        for row in addresses {
            let entry = try Self.catalog(source: "{ \"source\": \"git\", \"url\": \(Self.quoted(row.address)) }")
            #expect(entry.kind == .git, "\(row.address)")
            #expect(entry.source == row.shown, "\(row.address)")
        }

        let others: [(source: String, read: (kind: AIToolsCatalogKind, shown: String?))] = [
            ("{ \"source\": \"github\", \"repo\": \"example/tools\" }", (.git, "github.com/example/tools")),
            ("{ \"source\": \"github\", \"repo\": \"example/tools.git\" }", (.git, "github.com/example/tools")),
            ("{ \"source\": \"github\", \"repo\": \"alice:s3cret@example/tools\" }", (.git, nil)),
            ("{ \"source\": \"github\", \"repo\": \"example/tools?token=s3cret\" }", (.git, nil)),
            ("{ \"source\": \"github\", \"repo\": \"tools\" }", (.git, nil)),
            ("{ \"source\": \"github\" }", (.git, nil)),
            ("{ \"source\": \"directory\", \"path\": \"/Users/alice/tools\" }", (.folder, nil)),
            ("{ \"source\": \"url\", \"url\": \"https://git.example.com/marketplace.json\" }", (.other, nil)),
            ("{ \"source\": \"npm\", \"package\": \"tools\" }", (.other, nil)),
            ("\"https://git.example.com/tools\"", (.other, nil)),
        ]
        for row in others {
            let entry = try Self.catalog(source: row.source)
            #expect(entry.kind == row.read.kind, "\(row.source)")
            #expect(entry.source == row.read.shown, "\(row.source)")
        }
    }

    @Test func refreshIsBlockedForAFolderAndForARefusedName() throws {
        let folder = "{ \"source\": { \"source\": \"directory\", \"path\": \"/srv/example\" } }"
        let git = "{ \"source\": { \"source\": \"github\", \"repo\": \"example/tools\" } }"

        let list = try Self.catalogs("""
        "desk": \(folder), "-desk": \(folder), "tools": \(git), "-tools": \(git), "to ols": 3
        """)

        let expected: [AIToolsKnownCatalog] = [
            AIToolsKnownCatalog(name: "-desk", refreshBlock: .folderOnThisMac),
            AIToolsKnownCatalog(name: "-tools", refreshBlock: .nameNotAccepted),
            AIToolsKnownCatalog(name: "desk", refreshBlock: .folderOnThisMac),
            AIToolsKnownCatalog(name: "to ols", refreshBlock: .nameNotAccepted),
            AIToolsKnownCatalog(name: "tools", refreshBlock: nil),
        ]
        #expect(list.known == expected)
        #expect(list.entries.map(\.refreshBlock) == expected.map(\.refreshBlock))
    }

    // MARK: - settings

    @Test func enabledAndAutomaticUpdatesCountOnlyTrueAndFalse() throws {
        let settings = ClaudeSettingsFile.decode(Data("""
        { "later": 1,
          "enabledPlugins": { "on@alpha": true, "off@alpha": false, "one@alpha": 1, "text@alpha": "false" },
          "extraKnownMarketplaces": { "on": { "autoUpdate": true }, "off": { "autoUpdate": false },
                                      "number": { "autoUpdate": 0 }, "bare": {}, "broken": 4 } }
        """.utf8))

        let enabled: [(key: String, value: Bool?)] = [
            ("on@alpha", true), ("off@alpha", false), ("one@alpha", nil), ("text@alpha", nil), ("on@beta", nil),
        ]
        for row in enabled {
            let identity = try #require(AIToolsPluginIdentity(key: row.key, scope: .user))
            #expect(settings.isEnabled(identity) == row.value, "\(row.key)")
            #expect(ClaudeSettingsFile.missing.isEnabled(identity) == nil, "\(row.key)")
            #expect(ClaudeSettingsFile.damaged.isEnabled(identity) == nil, "\(row.key)")
        }

        // Settings first, then what the list of catalogs records.
        let updates: [(given: (catalog: String, recorded: Bool?), value: Bool?)] = [
            (("on", false), true), (("off", true), false), (("on", nil), true),
            (("number", true), true), (("bare", false), false), (("broken", true), true),
            (("unnamed", true), true), (("unnamed", nil), nil),
        ]
        for row in updates {
            #expect(settings.autoUpdate(catalog: row.given.catalog, recorded: row.given.recorded) == row.value, "\(row)")
            #expect(ClaudeSettingsFile.missing.autoUpdate(catalog: row.given.catalog, recorded: row.given.recorded) == row.given.recorded, "\(row)")
            #expect(ClaudeSettingsFile.damaged.autoUpdate(catalog: row.given.catalog, recorded: row.given.recorded) == nil, "\(row)")
        }

        for text in ["", "not json", "[]", "null", "true"] {
            #expect(ClaudeSettingsFile.decode(Data(text.utf8)) == .damaged, "\(text)")
        }
        let wrongTypes = ClaudeSettingsFile.decode(Data("{ \"enabledPlugins\": [], \"extraKnownMarketplaces\": 2 }".utf8))
        #expect(wrongTypes != .damaged)
        #expect(wrongTypes.autoUpdate(catalog: "on", recorded: true) == true)
    }

    // MARK: - helpers

    private static func installs(_ plugins: String) throws -> ClaudeInstalledPlugins {
        try ClaudeInstalledPlugins.decode(Data("{ \"version\": 2, \"plugins\": { \(plugins) } }".utf8))
    }

    private static func catalogs(_ members: String) throws -> ClaudeKnownCatalogs {
        try #require(ClaudeKnownCatalogs.decode(Data("{ \(members) }".utf8)))
    }

    private static func catalog(source: String) throws -> ClaudeKnownCatalogs.Entry {
        try #require(try catalogs("\"tools\": { \"source\": \(source) }").entries.first)
    }

    private static func quoted(_ text: String) throws -> String {
        String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    }

    private static func id(_ key: String) -> AIToolsPluginID {
        AIToolsPluginIdentity(key: key, scope: .user).map(AIToolsPluginID.plugin)
            ?? .incomplete(text: key, position: -1)
    }
}
