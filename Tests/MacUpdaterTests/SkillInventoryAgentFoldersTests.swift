import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("Listing the skills in the folders of Gemini CLI and Cursor")
struct SkillInventoryAgentFoldersTests {
    @Test func theirOwnFoldersAreListedAndOnlyCursorIsReadBelowCategories() async throws {
        let fixture = try ClaudeProfileFixture("skills-agents")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".agents/skills/shared")
        try fixture.link(".gemini/skills/shared", to: Self.url(fixture, ".agents/skills/shared"))
        try fixture.link(".cursor/skills/shared", to: Self.url(fixture, ".agents/skills/shared"))
        try Self.skill(fixture, ".gemini/skills/by-hand")
        try Self.skill(fixture, ".gemini/skills/group/too-deep-for-gemini")
        try Self.skill(fixture, ".cursor/skills/copied-by-cli")
        try Self.skill(fixture, ".cursor/skills/shipping/land-it")
        try Self.skill(fixture, ".cursor/skills/shipping/land-it/references/not-a-skill")
        try Self.skill(fixture, "kept/elsewhere")
        try fixture.link(".cursor/skills/linked-group", to: Self.url(fixture, "kept"))
        try fixture.write(#"""
        { "version": 3, "skills": { "copied-by-cli": { "source": "example/skills", "sourceType": "github",
          "skillFolderHash": "a", "installMode": "copy" } } }
        """#, to: ".agents/.skill-lock.json")
        let before = fixture.fingerprint()

        let listing = try await SkillInventory(home: fixture.home).global()

        #expect(fixture.fingerprint() == before)
        #expect(listing.problems == [])
        let shared = Self.url(fixture, ".agents/skills/shared").path
        func own(_ name: String, _ agent: AIToolsAgent, _ path: String) -> AIToolsSkill {
            AIToolsSkill(name: name, agent: agent, origin: .copiedFolder,
                         folder: Self.url(fixture, path).path, isLink: false)
        }
        #expect(listing.skills == [
            AIToolsSkill(name: "shared", agent: nil, origin: nil, folder: shared, isLink: false),
            own("by-hand", .geminiCLI, ".gemini/skills/by-hand"),
            AIToolsSkill(name: "shared", agent: .geminiCLI, origin: nil, folder: shared, isLink: true),
            AIToolsSkill(name: "copied-by-cli", agent: .cursor,
                         origin: .skillsCLI(source: "github.com/example/skills", folderHash: "a"),
                         folder: Self.url(fixture, ".cursor/skills/copied-by-cli").path, isLink: false),
            AIToolsSkill(name: "shared", agent: .cursor, origin: nil, folder: shared, isLink: true),
            own("land-it", .cursor, ".cursor/skills/shipping/land-it")
        ])
    }

    @Test(arguments: [(".gemini/skills", AIToolsAgent.geminiCLI), (".cursor/skills", .cursor)])
    func aLinkThatLeadsOutOrNowhereIsNamedAndIsNoSkill(folder: String, agent: AIToolsAgent) async throws {
        let fixture = try ClaudeProfileFixture("skills-agents-links")
        defer { fixture.tearDown() }
        try fixture.link("\(folder)/away", to: URL(filePath: "/usr/share"))
        try fixture.link("\(folder)/gone", to: Self.url(fixture, "nowhere"))

        let listing = try await SkillInventory(home: fixture.home).global()

        #expect(listing.skills == [])
        #expect(listing.problems == [
            .init(place: .entry(name: "away", agent: agent), reason: .outsideAllowedFolders),
            .init(place: .entry(name: "gone", agent: agent), reason: .brokenLink)
        ])
    }

    @Test(arguments: [(".gemini/skills", AIToolsAgent.geminiCLI), (".cursor/skills", .cursor)])
    func aFolderThatMayNotBeReadIsSaid(folder: String, agent: AIToolsAgent) async throws {
        let fixture = try ClaudeProfileFixture("skills-agents-closed")
        defer { fixture.tearDown() }
        try Self.skill(fixture, "\(folder)/hidden")
        let path = Self.url(fixture, folder).path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }

        let listing = try await SkillInventory(home: fixture.home).global()

        #expect(listing.skills == [])
        #expect(listing.problems == [.init(place: .folder(agent: agent), reason: .noPermission)])
    }

    @Test func aProjectsOwnFoldersOfBothAreListed() async throws {
        let fixture = try ClaudeProfileFixture("skills-agents-project")
        defer { fixture.tearDown() }
        try Self.skill(fixture, "work/.gemini/skills/review")
        try Self.skill(fixture, "work/.cursor/skills/deploy")

        let listing = try await SkillInventory(home: fixture.home).project(at: Self.url(fixture, "work"))

        #expect(listing.problems == [])
        #expect(listing.skills.map(\.name) == ["review", "deploy"])
        #expect(listing.skills.map(\.agent) == [.geminiCLI, .cursor])
        #expect(listing.skills.map(\.origin) == [.copiedFolder, .copiedFolder])
    }

    private static func skill(_ fixture: ClaudeProfileFixture, _ folder: String) throws {
        try fixture.write("---\nname: sample\n---\n", to: "\(folder)/SKILL.md")
    }

    private static func url(_ fixture: ClaudeProfileFixture, _ path: String) -> URL {
        fixture.home.appending(path: path, directoryHint: .notDirectory)
    }
}
