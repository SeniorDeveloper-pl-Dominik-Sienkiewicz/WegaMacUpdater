import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

/// What the copy of one catalog offers for a plugin. Each test has a home folder of its own, with a
/// catalog whose files anyone could have written.
@Suite("Asking a catalog copy about a plugin")
struct ClaudeCatalogCopyTests {
    private static let catalog = ".claude/plugins/marketplaces/sample-tools"
    private static let headSha = "1111111111111111111111111111111111111111"
    private static let otherSha = "2222222222222222222222222222222222222222"
    private static let entrySha = "3333333333333333333333333333333333333333"
    private static let unreadable = AIToolsCatalogOffer.unavailable(.pluginUnreadableInCatalog)

    @Test func theManifestAnswersBeforeTheEntryAndTheEntryBeforeARevision() throws {
        let fixture = try Self.fixture()
        defer { fixture.tearDown() }
        try Self.entries(fixture, """
            { "name": "manifest", "source": "./plugins/manifest", "version": "1.0.0" },
            { "name": "entry", "source": "./plugins/entry", "version": "2.0.0" },
            { "name": "bare", "source": "./plugins/bare" },
            { "name": "remote", "source": { "source": "url", "sha": "\(Self.entrySha)" }, "version": "3.0.0" },
            { "name": "remote-sha", "source": { "source": "url", "sha": "\(Self.entrySha)" } },
            { "name": "remote-bare", "source": { "source": "url", "sha": "main" } }
            """)
        try Self.manifest(fixture, "manifest", #"{ "version": "1.1.0" }"#)
        try Self.manifest(fixture, "entry", #"{ "name": "entry" }"#)
        try fixture.write("", to: "\(Self.catalog)/plugins/bare/README.md")
        try Self.git(fixture)
        let copy = try Self.open(fixture)

        #expect(copy.offer(for: "manifest") == .offers(.version("1.1.0"), from: .pluginManifest))
        #expect(copy.offer(for: "entry") == .offers(.version("2.0.0"), from: .catalogEntryVersion))
        #expect(copy.offer(for: "bare") == .offers(.revision(Self.headSha), from: .catalogRevision))
        #expect(copy.offer(for: "remote") == .offers(.version("3.0.0"), from: .catalogEntryVersion))
        #expect(copy.offer(for: "remote-sha") == .offers(.revision(Self.entrySha), from: .catalogEntryRevision))
        #expect(copy.offer(for: "remote-bare") == .nothing, "the revision of the catalog is not its own")
    }

    @Test func emptyAndUnknownVersionsGoOnAndARevisionInTheirPlaceEndsTheSearch() throws {
        let fixture = try Self.fixture()
        defer { fixture.tearDown() }
        try Self.entries(fixture, """
            { "name": "empty", "source": "./plugins/empty", "version": "2.0.0" },
            { "name": "unknown", "source": "./plugins/unknown", "version": "unknown" },
            { "name": "number", "source": "./plugins/number", "version": "" },
            { "name": "hashed", "source": "./plugins/hashed", "version": "2.0.0" },
            { "name": "hashed-entry", "source": { "source": "url", "sha": "\(Self.entrySha)" }, "version": "abcdefabcdef" }
            """)
        try Self.manifest(fixture, "empty", #"{ "version": "" }"#)
        try Self.manifest(fixture, "unknown", #"{ "version": "unknown" }"#)
        try Self.manifest(fixture, "number", #"{ "version": 3 }"#)
        try Self.manifest(fixture, "hashed", #"{ "version": "123456789012" }"#)
        try Self.git(fixture)
        let copy = try Self.open(fixture)

        #expect(copy.offer(for: "empty") == .offers(.version("2.0.0"), from: .catalogEntryVersion))
        #expect(copy.offer(for: "unknown") == .offers(.revision(Self.headSha), from: .catalogRevision))
        #expect(copy.offer(for: "number") == .offers(.revision(Self.headSha), from: .catalogRevision))
        #expect(copy.offer(for: "hashed") == .offers(.revision("123456789012"), from: .pluginManifest))
        #expect(copy.offer(for: "hashed-entry") == .offers(.revision("abcdefabcdef"), from: .catalogEntryRevision))
    }

    @Test func aPluginWhoseFilesCannotBeReadGetsNoWeakerAnswer() throws {
        let fixture = try Self.fixture()
        defer { fixture.tearDown() }
        let damaged = ["broken", "list", "folder", "locked", "linked-manifest", "gone", "climbing", "absolute", "linked"]
        let sources = ["gone": "./plugins/gone", "climbing": "./../elsewhere", "absolute": "/etc", "linked": "./plugins/linked"]
        try Self.entries(fixture, damaged.map { name in
            #"{ "name": "\#(name)", "source": "\#(sources[name] ?? "./plugins/\(name)")", "version": "1.0.0" }"#
        }.joined(separator: ",\n"))
        try Self.manifest(fixture, "broken", "{ \"version\": ")
        try Self.manifest(fixture, "list", #"["1.1.0"]"#)
        try fixture.write("", to: "\(Self.catalog)/plugins/folder/.claude-plugin/plugin.json/inside")
        try Self.manifest(fixture, "locked", #"{ "version": "1.1.0" }"#)
        try fixture.setPermissions(0, at: "\(Self.catalog)/plugins/locked/.claude-plugin/plugin.json")
        let elsewhere = ".claude/plugins/marketplaces/elsewhere"
        try fixture.write(#"{ "version": "9.0.0" }"#, to: "\(elsewhere)/.claude-plugin/plugin.json")
        try fixture.link("\(Self.catalog)/plugins/linked", to: fixture.home.appendingPathComponent(elsewhere))
        try fixture.link(
            "\(Self.catalog)/plugins/linked-manifest/.claude-plugin/plugin.json",
            to: fixture.home.appendingPathComponent("\(elsewhere)/.claude-plugin/plugin.json")
        )
        try Self.git(fixture)
        let copy = try Self.open(fixture)

        for name in damaged {
            #expect(copy.offer(for: name) == Self.unreadable, "\(name)")
        }
    }

    @Test func aCommonRootHidesOnlyThePluginsKeptInsideTheCatalog() throws {
        let fixture = try Self.fixture()
        defer { fixture.tearDown() }
        try fixture.write("""
            { "metadata": { "pluginRoot": "./plugins" }, "plugins": [
                { "name": "inside", "source": "./plugins/inside", "version": "1.0.0" },
                { "name": "short", "source": "inside" },
                { "name": "remote", "source": { "source": "url", "sha": "\(Self.entrySha)" } },
                { "name": "versioned", "source": { "source": "github" }, "version": "3.0.0" }
            ] }
            """, to: "\(Self.catalog)/.claude-plugin/marketplace.json")
        try Self.manifest(fixture, "inside", #"{ "version": "1.1.0" }"#)
        try Self.git(fixture)
        let copy = try Self.open(fixture)

        #expect(copy.offer(for: "inside") == Self.unreadable)
        #expect(copy.offer(for: "short") == Self.unreadable)
        #expect(copy.offer(for: "remote") == .offers(.revision(Self.entrySha), from: .catalogEntryRevision))
        #expect(copy.offer(for: "versioned") == .offers(.version("3.0.0"), from: .catalogEntryVersion))
    }

    @Test func theRevisionOfACatalogComesOnlyFromItsNamedRefOrItsStamp() throws {
        let named = "ref: refs/heads/main\n"
        let packed = """
            # pack-refs with: peeled fully-peeled sorted
            \(Self.entrySha) refs/heads/main-old
            \(Self.otherSha) refs/heads/main
            ^\(Self.entrySha)
            """
        let loose = [".git/HEAD": named, ".git/refs/heads/main": Self.headSha + "\n"]
        let cases: [RevisionCase] = [
            .init("the named ref, before the other two", loose.merging([".git/packed-refs": packed, ".gcs-sha": Self.entrySha]) { a, _ in a },
             Self.headSha),
            .init("packed refs", [".git/HEAD": named, ".git/packed-refs": packed], Self.otherSha),
            .init("the stamp of a copy without Git", [".gcs-sha": Self.entrySha + "\n"], Self.entrySha),
            .init("a HEAD that names no ref", [".git/HEAD": Self.headSha, ".gcs-sha": Self.entrySha], nil),
            .init("a HEAD that names no branch or tag", [".git/HEAD": "ref: packed-refs", ".git/packed-refs": Self.headSha], nil),
            .init("a ref that is nowhere", [".git/HEAD": named, ".gcs-sha": Self.entrySha], nil),
            .init("a ref that holds no revision", [".git/HEAD": named, ".git/refs/heads/main": "gone", ".git/packed-refs": packed], nil),
            .init("a ref that climbs out of .git", [".git/HEAD": "ref: refs/../../stolen", "stolen": Self.headSha], nil),
            .init("a stamp that holds no revision", [".gcs-sha": "latest"], nil),
            .init("no file at all", [:], nil),
        ]
        for one in cases {
            let fixture = try Self.fixture()
            defer { fixture.tearDown() }
            try Self.entries(fixture, #"{ "name": "bare", "source": "./" }"#)
            for (path, text) in one.files {
                try fixture.write(text, to: "\(Self.catalog)/\(path)")
            }
            let expected = one.revision.map { AIToolsCatalogOffer.offers(.revision($0), from: .catalogRevision) } ?? .nothing

            #expect(try Self.open(fixture).offer(for: "bare") == expected, "\(one.label)")
        }

        let fixture = try Self.fixture()
        defer { fixture.tearDown() }
        try Self.entries(fixture, #"{ "name": "bare", "source": "./" }"#)
        try fixture.write(named, to: "\(Self.catalog)/.git/HEAD")
        try fixture.write(packed, to: "\(Self.catalog)/.git/packed-refs")
        try fixture.write(Self.headSha, to: "\(Self.catalog)/stolen")
        try fixture.link("\(Self.catalog)/.git/refs/heads/main", to: fixture.home.appendingPathComponent("\(Self.catalog)/stolen"))
        #expect(try Self.open(fixture).offer(for: "bare") == .nothing, "a linked ref that leaves .git")
    }

    @Test func oneDamagedEntryAffectsOnlyThePluginItNames() throws {
        let fixture = try Self.fixture()
        defer { fixture.tearDown() }
        #expect(Self.copy(fixture) == nil, "no catalog file")
        for damaged in ["{ \"plugins\": [", "[]", #"{ "name": "sample-tools" }"#, #"{ "plugins": {} }"#] {
            try fixture.write(damaged, to: "\(Self.catalog)/.claude-plugin/marketplace.json")
            #expect(Self.copy(fixture) == nil, "\(damaged)")
        }

        try Self.entries(fixture, """
            "text", 7, { "source": "./plugins/nameless" }, { "name": 5 },
            { "name": "no-source", "version": "1.0.0" },
            { "name": "odd-source", "source": 1, "version": "1.0.0" },
            { "name": "good", "source": { "source": "url" }, "version": "2.0.0", "extra": [1] }
            """)
        let copy = try Self.open(fixture)

        #expect(copy.offer(for: "good") == .offers(.version("2.0.0"), from: .catalogEntryVersion))
        #expect(copy.offer(for: "no-source") == Self.unreadable)
        #expect(copy.offer(for: "odd-source") == Self.unreadable)
        #expect(copy.offer(for: "nameless") == .unavailable(.pluginNotInCatalog))
    }

    private struct RevisionCase {
        let label: String
        let files: [String: String]
        let revision: String?

        init(_ label: String, _ files: [String: String], _ revision: String?) {
            self.label = label
            self.files = files
            self.revision = revision
        }
    }

    private static func fixture() throws -> ClaudeProfileFixture {
        try ClaudeProfileFixture("catalog")
    }

    private static func entries(_ fixture: ClaudeProfileFixture, _ entries: String) throws {
        try fixture.write("{ \"plugins\": [\(entries)] }", to: "\(catalog)/.claude-plugin/marketplace.json")
    }

    private static func manifest(_ fixture: ClaudeProfileFixture, _ plugin: String, _ text: String) throws {
        try fixture.write(text, to: "\(catalog)/plugins/\(plugin)/.claude-plugin/plugin.json")
    }

    private static func git(_ fixture: ClaudeProfileFixture) throws {
        try fixture.write("ref: refs/heads/main\n", to: "\(catalog)/.git/HEAD")
        try fixture.write(headSha + "\n", to: "\(catalog)/.git/refs/heads/main")
    }

    private static func copy(_ fixture: ClaudeProfileFixture) -> ClaudeCatalogCopy? {
        let files = ClaudeProfileFiles(home: fixture.home)
        guard let folder = try? files.folder(at: fixture.home.appendingPathComponent(catalog).path) else { return nil }
        return ClaudeCatalogCopy.open(folder, files: files)
    }

    private static func open(_ fixture: ClaudeProfileFixture) throws -> ClaudeCatalogCopy {
        try #require(copy(fixture))
    }
}
