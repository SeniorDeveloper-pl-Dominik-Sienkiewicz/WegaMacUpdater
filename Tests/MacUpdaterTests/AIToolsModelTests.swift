import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport

@Suite("Claude Code plugin types and small rules")
struct AIToolsModelTests {

    // MARK: - identity

    @Test func keySplitsAtItsLastAtSignAndKeepsTheScope() {
        // The parts are the name and the catalog; none means no identity.
        let cases: [(key: String, parts: [String])] = [
            ("tool@alpha", ["tool", "alpha"]),
            ("@scope/tool@alpha", ["@scope/tool", "alpha"]),
            ("tool@@alpha", ["tool@", "alpha"]),
            ("tool", []),
            ("@alpha", []),
            ("tool@", []),
            ("@", []),
            ("", []),
            // A name or a catalog that is a path gives no identity.
            ("/Users/anna/tool@alpha", []),
            ("~/tool@alpha", []),
            ("File:tool@alpha", []),
            ("tool@/Users/anna/dev", []),
            ("tool@~anna", []),
            ("tool@FILE:///dev", []),
            ("tool@~/dev@alpha", []),
            ("a~/b@profile:alpha", ["a~/b", "profile:alpha"]),
        ]
        for row in cases {
            let identity = AIToolsPluginIdentity(key: row.key, scope: .user)
            #expect(identity?.name == row.parts.first, "\(row.key)")
            #expect(identity?.catalog == row.parts.last, "\(row.key)")
            #expect(identity?.claudeKey == (row.parts.isEmpty ? nil : row.key), "\(row.key)")
        }

        let scopes: [(name: String, scope: AIToolsScope)] = [
            ("user", .user), ("project", .project), ("local", .local), ("managed", .managed),
            ("synced", .other("synced")), ("User", .other("User")),
        ]
        for row in scopes {
            #expect(AIToolsScope(name: row.name) == row.scope, "\(row.name)")
        }
    }

    // MARK: - revision form

    @Test func revisionIsTwelveOrFortyHexadecimalCharacters() {
        let cases: [(text: String, hasForm: Bool)] = [
            ("c542f51da8ea", true),
            ("123456789012", true),
            ("C542F51DA8EA", true),
            (String(repeating: "a1", count: 20), true),
            (String(repeating: "7", count: 40), true),
            (String(repeating: "a", count: 11), false),
            (String(repeating: "a", count: 13), false),
            (String(repeating: "a", count: 39), false),
            (String(repeating: "a", count: 41), false),
            ("c542f51da8eg", false),
            ("1.2.3-beta.4", false),
            (String(repeating: "\u{FF11}", count: 12), false),
            ("", false),
        ]
        for row in cases {
            #expect(AIToolsRevision.hasForm(row.text) == row.hasForm, "\(row.text)")
        }
    }

    // MARK: - installed facts

    @Test func installStatesAVersionARevisionBothOrNeither() {
        let short = "c542f51da8ea"
        let long = "c542f51da8ea0000000000000000000000000000"
        // Stated: `version` and `gitCommitSha`. Read: the version and the revision.
        let cases: [(stated: (String?, String?), read: (String?, String?))] = [
            (("1.9.0", long), ("1.9.0", long)),
            (("1.9.0", nil), ("1.9.0", nil)),
            ((nil, long), (nil, long)),
            ((nil, nil), (nil, nil)),
            (("", ""), (nil, nil)),
            (("unknown", nil), (nil, nil)),
            (("unknown", long), (nil, long)),
            ((short, nil), (nil, short)),
            ((short, long), (nil, short)),
            (("123456789012", nil), (nil, "123456789012")),
            (("1.9.0", "not-a-revision"), ("1.9.0", nil)),
        ]
        for row in cases {
            let facts = AIToolsInstalledFacts(version: row.stated.0, gitCommitSha: row.stated.1)
            #expect(facts.version == row.read.0, "\(row.stated)")
            #expect(facts.revision == row.read.1, "\(row.stated)")
        }

        let readings: [(text: String?, fact: AIToolsFact?)] = [
            ("2.0.0", .version("2.0.0")), (short, .revision(short)), (long, .revision(long)),
            ("unknown", nil), ("", nil), (nil, nil),
            ("/Users/anna/1.0.0", nil), ("~/1.0.0", nil), ("file:1.0.0", nil), ("FILE:///1.0.0", nil),
            ("1.0/2", .version("1.0/2")),
        ]
        for row in readings {
            #expect(AIToolsFact.reading(row.text) == row.fact, "\(row.text ?? "nil")")
        }
    }

    // MARK: - same revision

    @Test func twelveCharactersMatchTheStartOfForty() {
        let short = "c542f51da8ea"
        let long = "c542f51da8ea0123456789012345678901234567"
        let cases: [(pair: (String, String), same: Bool)] = [
            ((short, short), true),
            ((long, long), true),
            ((short, long), true),
            ((long, short), true),
            ((short, "c542f51da8eb"), false),
            ((long, "c542f51da8ea9999999999999999999999999999"), false),
            (("da8ea0123456", long), false),
            (("c542f51da8e", long), false),
            ((short, short + "0"), false),
            ((short.uppercased(), short), true),
            ((long, long.uppercased()), true),
            ((short.uppercased(), long), true),
            ((short, long.uppercased()), true),
            ((short.uppercased(), "c542f51da8eb"), false),
        ]
        for row in cases {
            #expect(AIToolsRevision.same(row.pair.0, row.pair.1) == row.same, "\(row.pair)")
        }
    }

    // MARK: - counts

    @Test func onlyNewerIsCountedAndOlderNeedsNoAttention() {
        // Given: the result and whether the plugin is on. Then: newer and needing attention.
        let cases: [(given: (AIToolsComparison, Bool?), then: (Bool, Bool))] = [
            ((.newer, true), (true, false)),
            ((.newer, false), (true, false)),
            ((.newer, nil), (true, false)),
            ((.equal, true), (false, false)),
            ((.older, true), (false, false)),
            ((.notComparable(.versionAgainstRevision), true), (false, true)),
            ((.noData(.catalogUnknown), false), (false, true)),
        ]
        for row in cases {
            let plugin = Self.plugin(comparison: row.given.0, isEnabled: row.given.1)
            #expect(plugin.isNewer == row.then.0, "\(row.given)")
            #expect(plugin.needsAttention == row.then.1, "\(row.given)")
        }

        let incomplete = Self.plugin(id: .incomplete(text: "lost", position: 3), comparison: .noData(.incompleteEntry))
        let result = AIToolsCheckResult(
            checkedAt: Date(timeIntervalSince1970: 0),
            plugins: cases.map { Self.plugin(comparison: $0.given.0, isEnabled: $0.given.1) } + [incomplete],
            catalogs: [],
            isCatalogListReadable: true,
            otherScopeCount: 0,
            otherScopesAreProjectsOnly: true
        )
        #expect(result.newerCount == 3)
        #expect(result.attentionCount == 3)
        #expect(result.incompleteCount == 1)
    }

    // MARK: - writable

    @Test func onlyAFullIdentityMayBeWritten() throws {
        let full = Self.plugin()
        let incomplete = Self.plugin(id: .incomplete(text: "lost@", position: 0), comparison: .equal)

        #expect(full.mayBeWritten)
        #expect(full.displayName == "tool")
        #expect(full.catalogName == "alpha")
        #expect(!incomplete.mayBeWritten)
        #expect(incomplete.displayName == "lost@")
        #expect(incomplete.catalogName == nil)
        #expect(incomplete.needsAttention)

        let saved = try JSONEncoder().encode([full, incomplete])
        #expect(try JSONDecoder().decode([AIToolsPlugin].self, from: saved) == [full, incomplete])
        let forged = String(decoding: saved, as: UTF8.self).replacingOccurrences(of: "{\"", with: "{\"mayBeWritten\":true,\"")
        let read = try JSONDecoder().decode([AIToolsPlugin].self, from: Data(forged.utf8))
        #expect(read.map(\.mayBeWritten) == [true, false])
    }

    // MARK: - catalog names

    @Test func catalogNameIsAcceptedOnlyWhenItIsPlain() {
        let cases: [(name: String, accepted: Bool)] = [
            ("alpha", true),
            ("maister-plugins", true),
            ("Alpha_2.beta", true),
            ("9lives", true),
            ("", false),
            ("-alpha", false),
            (".alpha", false),
            ("_alpha", false),
            ("al pha", false),
            ("al/pha", false),
            ("alpha;rm", false),
            ("alpha\n", false),
            ("zażółć", false),
            ("\u{FF21}lpha", false),
        ]
        for row in cases {
            #expect(AIToolsCatalogName.isAccepted(row.name) == row.accepted, "\(row.name)")
        }
    }

    // MARK: - samples

    @Test func samplesHoldNoUserPathNoForeignAddressAndNoToken() throws {
        let samples: [(name: String, holds: String)] = [
            ("claude-installed-plugins.json", "__PROFILE__/"),
            ("claude-known-marketplaces.json", "__PROFILE__/"),
            ("claude-marketplace-sha-entry.json", "https://git.example.com/"),
            ("claude-refresh-ok.json", "https://git.example.com/"),
            ("claude-refresh-unreachable.json", "https://git.example.com/"),
            ("claude-refresh-not-configured.json", "https://git.example.com/"),
        ]
        let fixtures = PackageSourceLocator.packageRoot().appendingPathComponent("Tests/MacUpdaterTests/Fixtures")
        let address = try Regex("(?:[a-z+]+://|git@)([^/:\"\\\\ ]+)")
        let forbidden = ["/Users/", "/home/", "/var/folders/", "~/", "ghp_", "gho_", "github_pat_", "glpat-", "sk-ant-", "xox", "Bearer ", "token", "password"]

        for sample in samples {
            let text = try String(contentsOf: fixtures.appendingPathComponent(sample.name), encoding: .utf8)
            #expect(throws: Never.self, "\(sample.name)") { try JSONSerialization.jsonObject(with: Data(text.utf8)) }
            #expect(text.contains(sample.holds), "\(sample.name)")
            for mark in forbidden {
                #expect(!text.localizedCaseInsensitiveContains(mark), "\(sample.name) holds \(mark)")
            }
            for match in text.matches(of: address) {
                let host = String(match.output[1].substring ?? "")
                let isExample = !host.contains("@") && (host == "example.com" || host.hasSuffix(".example.com"))
                #expect(isExample, "\(sample.name): \(host)")
            }
            for match in text.matches(of: try Regex("\"repo\"\\s*:\\s*\"([^\"]*)\"")) {
                #expect(String(match.output[1].substring ?? "").hasPrefix("example/"), "\(sample.name)")
            }
        }
    }

    // MARK: - helpers

    private static func plugin(
        id: AIToolsPluginID? = nil,
        comparison: AIToolsComparison = .equal,
        isEnabled: Bool? = true
    ) -> AIToolsPlugin {
        AIToolsPlugin(
            id: id ?? .plugin(AIToolsPluginIdentity(key: "tool@alpha", scope: .user)!),
            installedVersion: "1.0.0",
            installedRevision: nil,
            isEnabled: isEnabled,
            comparison: comparison,
            evidence: AIToolsEvidence(source: nil, offered: nil, catalogDate: nil, comparedBy: nil),
            contents: .unknown
        )
    }
}
