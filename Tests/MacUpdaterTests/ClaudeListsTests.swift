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

    // MARK: - helpers

    private static func installs(_ plugins: String) throws -> ClaudeInstalledPlugins {
        try ClaudeInstalledPlugins.decode(Data("{ \"version\": 2, \"plugins\": { \(plugins) } }".utf8))
    }

    private static func id(_ key: String) -> AIToolsPluginID {
        AIToolsPluginIdentity(key: key, scope: .user).map(AIToolsPluginID.plugin)
            ?? .incomplete(text: key, position: -1)
    }
}
