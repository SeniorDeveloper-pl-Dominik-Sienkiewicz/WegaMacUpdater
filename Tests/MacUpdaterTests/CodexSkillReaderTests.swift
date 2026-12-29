import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Reading the skills of Codex")
struct CodexSkillReaderTests {
    private static let skills = ".codex/skills"

    @Test func aStandaloneSkillNamesWhereItCameFromOnlyWhenThatIsKnown() async throws {
        let home = try CleanupTempHome()
        try Self.lock(home, version: 3, names: ["managed", "duplicated"])
        try home.file(".agents/skills/managed/SKILL.md", text: "managed")
        try home.symlink("\(Self.skills)/managed", to: home.url(".agents/skills/managed").path)
        try home.file("\(Self.skills)/copied/SKILL.md", text: "copied")
        try home.file("\(Self.skills)/duplicated/SKILL.md", text: "duplicated")
        try home.directory("work/.git")
        try home.file("work/own/SKILL.md", text: "own")
        try home.symlink("\(Self.skills)/own", to: home.url("work/own").path)

        let read = await Self.read(home)

        #expect(read.standalone.map(\.name) == ["copied", "duplicated", "managed", "own"])
        #expect(read.standalone.map(\.origin) == [
            .copiedFolder, nil, .skillsCLI(source: "github.com/owner/repository", folderHash: "abc123"),
            .gitCopy(repository: home.url("work").path),
        ])
        #expect(read.standalone.map(\.folder) == [
            home.url("\(Self.skills)/copied").path, home.url("\(Self.skills)/duplicated").path,
            home.url(".agents/skills/managed").path, home.url("work/own").path,
        ])
        #expect(read.standalone.map(\.isLink) == [false, false, true, true])
        #expect(read.standalone.allSatisfy { $0.agent == .codex })
    }

    @Test func aSharedSkillHasTheOriginTheInventoryOfSharedSkillsGivesIt() async throws {
        let home = try CleanupTempHome()
        try Self.lock(home, version: 3, names: ["Managed Skill"])
        for name in ["managed-skill", "unlisted"] {
            try home.file(".agents/skills/\(name)/SKILL.md", text: name)
            try home.symlink("\(Self.skills)/\(name)", to: home.url(".agents/skills/\(name)").path)
        }

        let shared = try await SkillInventory(home: home.home).global().skills
        let read = await Self.read(home)

        #expect(shared.map(\.origin) == [
            .skillsCLI(source: "github.com/owner/repository", folderHash: "abc123"), nil,
        ])
        #expect(read.standalone.map(\.origin) == shared.map(\.origin))
    }

    @Test func aLockInAnUnknownFormatTellsNoOrigin() async throws {
        let home = try CleanupTempHome()
        try Self.lock(home, version: 4, names: ["managed"])
        try home.file(".agents/skills/managed/SKILL.md", text: "managed")
        try home.symlink("\(Self.skills)/managed", to: home.url(".agents/skills/managed").path)
        try home.file("\(Self.skills)/copied/SKILL.md", text: "copied")

        let read = await Self.read(home)

        #expect(read.standalone.map(\.origin) == [nil, nil])
    }

    @Test func whatCodexBringsItselfIsKeptApartAndWhatIsNoSkillIsLeftOut() async throws {
        let home = try CleanupTempHome()
        try home.file("\(Self.skills)/.system/bundled/SKILL.md", text: "bundled")
        try home.file("\(Self.skills)/synced/shared/SKILL.md", text: "shared")
        try home.file("\(Self.skills)/.trash/old/SKILL.md", text: "old")
        try home.file("\(Self.skills)/notes/README.md", text: "no skill")
        try home.symlink("\(Self.skills)/escaping", to: "/usr/share")
        try home.symlink("\(Self.skills)/dangling", to: home.url("gone").path)

        let read = await Self.read(home)

        #expect(read.standalone.isEmpty)
        #expect(read.clientManaged.map(\.name) == ["bundled", "shared"])
        #expect(read.unreadableCount == 2)
    }

    @Test func theSkillsOfAnInstalledPluginBelongToIt() async throws {
        let home = try CleanupTempHome()
        try home.file(".codex/config.toml", text: """
            [plugins."plain@tools"]
            [plugins."named@tools"]
            [plugins."browser@openai-bundled"]
            """)
        let cache = ".codex/plugins/cache"
        try home.file("\(cache)/tools/plain/1.0.0/skills/review/SKILL.md", text: "review")
        try home.file("\(cache)/tools/named/1.0.0/.codex-plugin/plugin.json", text: """
            { "skills": ["./extra", "./single", "../../outside"] }
            """)
        try home.file("\(cache)/tools/named/1.0.0/extra/listed/SKILL.md", text: "listed")
        try home.file("\(cache)/tools/named/1.0.0/single/SKILL.md", text: "single")
        try home.file("\(cache)/tools/named/1.0.0/skills/replaced/SKILL.md", text: "replaced")
        try home.file("\(cache)/tools/outside/SKILL.md", text: "outside")
        try home.file("\(cache)/openai-bundled/browser/1.0.0/skills/browse/SKILL.md", text: "browse")
        try home.file("\(cache)/account/remote/1.0.0/skills/remote-skill/SKILL.md", text: "remote")
        try home.file("\(cache)/account/remote/.codex-remote-plugin-install.json", text: "{}")

        let read = await Self.read(home)

        #expect(read.plugin.map(\.name) == ["listed", "single", "review"])
        #expect(read.plugin.map(\.origin) == [
            Self.origin("named@tools"), Self.origin("named@tools"), Self.origin("plain@tools"),
        ])
        #expect(read.clientManaged.map(\.origin) == [Self.origin("browser@openai-bundled")])
        #expect(read.standalone.isEmpty)
        #expect(read.unreadableCount == 1)
    }

    private static func origin(_ key: String) -> AIToolsSkillOrigin? {
        AIToolsPluginIdentity(key: key, scope: .user).map(AIToolsSkillOrigin.plugin)
    }

    private static func lock(_ home: CleanupTempHome, version: Int, names: [String]) throws {
        let entries = names.map { name in
            #""\#(name)": { "source": "owner/repository", "sourceType": "github", "skillFolderHash": "abc123" }"#
        }
        try home.file(".agents/.skill-lock.json", text: #"{ "version": \#(version), "skills": { \#(entries.joined(separator: ",")) } }"#)
    }

    private static func read(_ home: CleanupTempHome) async -> AIToolsCodexSkills {
        let plugins: [AIToolsCodexPlugin] = if case .result(let result) = try? await CodexPluginReader(home: home.home).read() {
            result.plugins
        } else {
            []
        }
        return await CodexSkillReader(home: home.home).read(plugins: plugins)
    }
}
