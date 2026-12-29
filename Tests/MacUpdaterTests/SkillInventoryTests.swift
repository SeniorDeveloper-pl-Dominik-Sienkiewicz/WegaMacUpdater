import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("Listing skills and where they came from")
struct SkillInventoryTests {
    private static let lock = ".agents/.skill-lock.json"
    private static let pluginList = ".claude/plugins/installed_plugins.json"
    private static let treeHash = String(repeating: "a", count: 40)

    @Test func eachGlobalSkillNamesTheOriginItsFilesProveAndNothingIsChanged() async throws {
        let fixture = try ClaudeProfileFixture("skills-origins")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".agents/skills/find-skills")
        try Self.skill(fixture, ".agents/skills/placed")
        try fixture.link(".claude/skills/find-skills", to: Self.url(fixture, ".agents/skills/find-skills"))
        try Self.skill(fixture, ".claude/skills/handmade")
        try Self.skill(fixture, ".claude/skills/cloned")
        try fixture.write("", to: ".claude/skills/cloned/.git/HEAD")
        try Self.skill(fixture, ".claude/skills/.trash/old")
        try fixture.write("", to: ".claude/skills/README.md")
        try fixture.write("", to: ".claude/skills/no-manifest/notes.md")
        try fixture.write(Self.lockText(["Find Skills": Self.entry()]), to: Self.lock)
        let before = fixture.fingerprint()

        let listing = try await SkillInventory(home: fixture.home).global()

        #expect(fixture.fingerprint() == before)
        #expect(listing.problems == [])
        #expect(listing.managed == [])
        let installed = AIToolsSkillOrigin.skillsCLI(source: "github.com/example/skills", folderHash: Self.treeHash)
        let shared = Self.url(fixture, ".agents/skills/find-skills").path
        #expect(listing.skills == [
            AIToolsSkill(name: "find-skills", agent: nil, origin: installed, folder: shared, isLink: false),
            AIToolsSkill(name: "placed", agent: nil, origin: nil,
                         folder: Self.url(fixture, ".agents/skills/placed").path, isLink: false),
            AIToolsSkill(name: "cloned", agent: .claudeCode,
                         origin: .gitCopy(repository: Self.url(fixture, ".claude/skills/cloned").path),
                         folder: Self.url(fixture, ".claude/skills/cloned").path, isLink: false),
            AIToolsSkill(name: "find-skills", agent: .claudeCode, origin: installed, folder: shared, isLink: true),
            AIToolsSkill(name: "handmade", agent: .claudeCode, origin: .copiedFolder,
                         folder: Self.url(fixture, ".claude/skills/handmade").path, isLink: false)
        ])
    }

    @Test func aPluginSkillNamesItsPluginAndOtherScopesAreNotListed() async throws {
        let fixture = try ClaudeProfileFixture("skills-plugins")
        defer { fixture.tearDown() }
        let cache = ".claude/plugins/cache/tools"
        try Self.skill(fixture, "\(cache)/formatter/1.0.0/skills/format")
        try Self.skill(fixture, "\(cache)/deploy/1.0.0/skills/ship")
        try Self.skill(fixture, "elsewhere/skills/stray")
        try fixture.write(#"""
        { "version": 2, "plugins": {
          "deploy@tools": [{ "scope": "project", "installPath": "\#(Self.url(fixture, "\(cache)/deploy/1.0.0").path)" }],
          "gone@tools": [{ "scope": "user", "installPath": "\#(Self.url(fixture, "\(cache)/gone/1.0.0").path)" }],
          "formatter@tools": [{ "scope": "user", "installPath": "\#(Self.url(fixture, "\(cache)/formatter/1.0.0").path)" }],
          "stray@tools": [{ "scope": "user", "installPath": "\#(Self.url(fixture, "elsewhere").path)" }] } }
        """#, to: Self.pluginList)

        let listing = try await SkillInventory(home: fixture.home).global()

        let formatter = try #require(AIToolsPluginIdentity(key: "formatter@tools", scope: .user))
        let stray = try #require(AIToolsPluginIdentity(key: "stray@tools", scope: .user))
        #expect(listing.skills == [
            AIToolsSkill(name: "format", agent: .claudeCode, origin: .plugin(formatter),
                         folder: Self.url(fixture, "\(cache)/formatter/1.0.0/skills/format").path, isLink: false)
        ])
        let gone = try #require(AIToolsPluginIdentity(key: "gone@tools", scope: .user))
        #expect(listing.problems == [
            .init(place: .plugin(gone), reason: .unreadable),
            .init(place: .plugin(stray), reason: .outsideAllowedFolders)
        ])
    }

    @Test(arguments: [
        ("{ ", SkillInventory.Reason.unknownFormat),
        (#"{ "version": 4, "skills": {} }"#, .unknownFormat),
        (#"{ "version": 3, "skills": { "handmade": "text" } }"#, .unknownFormat)
    ])
    func aLockThatCannotBeReadIsSaidAndNoOriginIsGuessed(text: String, reason: SkillInventory.Reason) async throws {
        let fixture = try ClaudeProfileFixture("skills-lock")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".agents/skills/placed")
        try Self.skill(fixture, ".claude/skills/handmade")
        try fixture.write(text, to: Self.lock)

        let listing = try await SkillInventory(home: fixture.home).global()

        #expect(listing.skills.map(\.origin) == [nil, nil])
        #expect(listing.problems == [.init(place: .lock, reason: reason)])
    }

    @Test func aLockThatIsALinkToNothingIsNotTakenForNoLock() async throws {
        let fixture = try ClaudeProfileFixture("skills-lost-lock")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".claude/skills/handmade")
        try fixture.link(Self.lock, to: Self.url(fixture, "gone.json"))

        let listing = try await SkillInventory(home: fixture.home).global()

        #expect(listing.skills.map(\.origin) == [nil])
        #expect(listing.problems == [.init(place: .lock, reason: .brokenLink)])
    }

    @Test func theLockNamesACopyOnlyWhenItSaysSoAndShowsOnlyAPlainSource() async throws {
        let fixture = try ClaudeProfileFixture("skills-entries")
        defer { fixture.tearDown() }
        for folder in [".agents/skills/private", ".agents/skills/twice-named", ".claude/skills/copied-by-cli",
                       ".claude/skills/same-name"] {
            try Self.skill(fixture, folder)
        }
        try fixture.write(Self.lockText([
            "private": Self.entry(source: "https://user:secret@example.com/a/b", type: "git", hash: ""),
            "Twice Named": Self.entry(),
            "twice-named": Self.entry(),
            "copied-by-cli": Self.entry(extra: #", "installMode": "copy""#),
            "same-name": Self.entry()
        ]), to: Self.lock)

        let listing = try await SkillInventory(home: fixture.home).global()

        #expect(listing.skills.map(\.name) == ["private", "twice-named", "copied-by-cli", "same-name"])
        #expect(listing.skills.map(\.origin) == [
            .skillsCLI(source: nil, folderHash: nil),
            nil,
            .skillsCLI(source: "github.com/example/skills", folderHash: Self.treeHash),
            .copiedFolder
        ])
    }

    @Test func aLinkThatCannotBeFollowedIsNamedWithItsReasonAndIsNoSkill() async throws {
        let fixture = try ClaudeProfileFixture("skills-links")
        let outside = try ClaudeProfileFixture("skills-outside")
        defer { fixture.tearDown(); outside.tearDown() }
        try Self.skill(outside, "skill")
        try fixture.link(".claude/skills/broken", to: Self.url(fixture, ".agents/skills/gone"))
        try fixture.link(".claude/skills/circle", to: Self.url(fixture, ".claude/skills/circle"))
        try fixture.link(".claude/skills/out", to: Self.url(outside, "skill"))

        let listing = try await SkillInventory(home: fixture.home).global()

        #expect(listing.skills == [])
        #expect(listing.problems == [
            .init(place: .entry(name: "broken", agent: .claudeCode), reason: .brokenLink),
            .init(place: .entry(name: "circle", agent: .claudeCode), reason: .unreadable),
            .init(place: .entry(name: "out", agent: .claudeCode), reason: .outsideAllowedFolders)
        ])
    }

    @Test func skillsTheClientSyncsAreListedApart() async throws {
        let fixture = try ClaudeProfileFixture("skills-synced")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".claude/skills/synced/a_b/report")
        try fixture.write("", to: ".claude/skills/synced/.bucket-a")

        let listing = try await SkillInventory(home: fixture.home).global()

        #expect(listing.skills == [])
        #expect(listing.managed == [
            AIToolsSkill(name: "report", agent: .claudeCode, origin: nil,
                         folder: Self.url(fixture, ".claude/skills/synced/a_b/report").path, isLink: false)
        ])
    }

    @Test func aProjectIsReadOnlyWhenItsFolderIsPassedAndWithItsOwnLock() async throws {
        let fixture = try ClaudeProfileFixture("skills-project")
        defer { fixture.tearDown() }
        try Self.skill(fixture, "work/.agents/skills/whole")
        try Self.skill(fixture, "work/.agents/skills/manifest-only")
        try Self.skill(fixture, "work/.claude/skills/handmade")
        let hash = String(repeating: "b", count: 64)
        try fixture.write(#"""
        { "version": 1, "skills": {} }
        """#, to: Self.lock)
        try fixture.write(#"""
        { "version": 2, "skills": {
          "whole": { "source": "example/skills", "sourceType": "github", "computedHash": "\#(hash)" },
          "manifest-only": { "source": "./local", "sourceType": "local", "computedHash": "\#(hash)",
                             "computedHashScope": "skill-file" } } }
        """#, to: "work/skills-lock.json")
        let inventory = SkillInventory(home: fixture.home)

        let global = try await inventory.global()
        let project = try await inventory.project(at: Self.url(fixture, "work"))

        #expect(global.skills == [])
        #expect(project.problems == [])
        #expect(project.skills.map(\.name) == ["manifest-only", "whole", "handmade"])
        #expect(project.skills.map(\.agent) == [nil, nil, .claudeCode])
        #expect(project.skills.map(\.origin) == [
            .skillsCLI(source: nil, folderHash: nil),
            .skillsCLI(source: "github.com/example/skills", folderHash: hash),
            .copiedFolder
        ])
    }

    private static func skill(_ fixture: ClaudeProfileFixture, _ folder: String) throws {
        try fixture.write("---\nname: sample\n---\n", to: "\(folder)/SKILL.md")
    }

    private static func url(_ fixture: ClaudeProfileFixture, _ path: String) -> URL {
        fixture.home.appending(path: path, directoryHint: .notDirectory)
    }

    private static func entry(
        source: String = "example/skills", type: String = "github",
        hash: String = SkillInventoryTests.treeHash, extra: String = ""
    ) -> String {
        #"{ "source": "\#(source)", "sourceType": "\#(type)", "skillFolderHash": "\#(hash)"\#(extra) }"#
    }

    private static func lockText(_ entries: [String: String]) -> String {
        let skills = entries.map { #""\#($0.key)": \#($0.value)"# }.joined(separator: ", ")
        return #"{ "version": 3, "skills": { \#(skills) } }"#
    }
}
