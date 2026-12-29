import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("One skill in several places, and several skills under one name")
struct SkillGroupsTests {
    private typealias Refusal = SkillGroupsCanonicalLocation.Refusal

    @Test func twoLinksAndACopyAreTwoInstallsAndTheSharedOneListsBothAgents() {
        let groups = SkillGroups(of: [
            skill("review", agent: .codex, folder: "/h/.agents/skills/review", isLink: true),
            skill("review", agent: .cursor, folder: "/h/copy/review"),
            skill("review", agent: .claudeCode, folder: "/h/.agents/skills/review", isLink: true),
            skill("review", agent: nil, folder: "/h/.agents/skills/review"),
        ])

        #expect(groups.installs.map(\.folder) == ["/h/.agents/skills/review", "/h/copy/review"])
        #expect(groups.installs.map(\.agents) == [[.claudeCode, .codex], [.cursor]])
        #expect(groups.installs.map(\.isInSharedFolder) == [true, false])
        #expect(groups.installs.map { $0.places.count } == [3, 1])
        #expect(groups.duplicates == [
            SkillGroups.Duplicate(name: "review", folders: ["/h/.agents/skills/review", "/h/copy/review"]),
        ])
    }

    @Test func aFolderUnderTwoNamesIsOneInstallAndNoDuplicate() {
        let groups = SkillGroups(of: [
            skill("review", agent: nil, folder: "/h/.agents/skills/review"),
            skill("check", agent: .claudeCode, folder: "/h/.agents/skills/review", isLink: true),
            skill("Review", agent: .claudeCode, folder: "/h/.claude/skills/Review"),
        ])

        #expect(groups.installs.count == 2)
        #expect(groups.duplicates.isEmpty)
    }

    @Test func theOrderOfTheInputChangesNothing() {
        let skills = [
            skill("b", agent: .codex, folder: "/h/z"),
            skill("a", agent: .codex, folder: "/h/y"),
            skill("b", agent: nil, folder: "/h/x"),
            skill("a", agent: .claudeCode, folder: "/h/w"),
            skill("c", agent: .claudeCode, folder: "/h/y", isLink: true),
        ]

        #expect(SkillGroups(of: skills) == SkillGroups(of: skills.reversed()))
        #expect(SkillGroups(of: skills).duplicates.map(\.name) == ["a", "b"])
    }

    @Test func aPathIsFollowedThroughEveryLink() throws {
        let home = try CleanupTempHome()
        try home.directory("bounds/real/review")
        try home.file("bounds/real/review/SKILL.md", text: "review")
        try home.symlink("bounds/agent/review", to: "hop")
        try home.symlink("bounds/agent/hop", to: "../real/review")
        try home.symlink("linked-bounds", to: "bounds")
        let real = home.url("bounds/real/review").path

        let location = SkillGroupsCanonicalLocation(bounds: [home.url("bounds").path])
        #expect(try location.resolve(home.url("bounds/agent/review").path) == real)
        #expect(try location.resolve(real + "/SKILL.md") == real + "/SKILL.md")

        let throughALink = SkillGroupsCanonicalLocation(bounds: [home.url("linked-bounds").path])
        #expect(try throughALink.resolve(home.url("linked-bounds/agent/review").path) == real)
    }

    @Test func aPathThatCannotBeFollowedOrLeavesTheBoundsSaysWhy() throws {
        let home = try CleanupTempHome()
        try home.directory("skills-other/review")
        try home.symlink("skills/loop", to: "back")
        try home.symlink("skills/back", to: "loop")
        try home.symlink("skills/outside", to: "../skills-other/review")
        try home.symlink("skills/outside-nothing", to: "../nothing")
        try home.symlink("skills/broken", to: "nothing")
        let location = SkillGroupsCanonicalLocation(bounds: [home.url("skills").path, home.url("absent").path])

        for (path, refusal) in [
            (home.url("skills/loop").path, Refusal.cycle),
            (home.url("skills/outside").path, .outside),
            (home.url("skills/outside-nothing").path, .outside),
            (home.url("skills-other/review").path, .outside),
            (home.url("skills/broken").path, .broken),
            ("skills/broken", .outside),
        ] {
            #expect(throws: refusal, "\(path)") { try location.resolve(path) }
        }
    }

    @Test func linksThatLeadNowhereAllowedAreListedWithTheReason() throws {
        let home = try CleanupTempHome()
        try home.directory("skills/real")
        try home.directory("elsewhere")
        try home.symlink("skills/good", to: "real")
        try home.symlink("skills/broken", to: "nothing")
        try home.symlink("skills/loop", to: "loop")
        try home.symlink("skills/outside", to: "../elsewhere")
        let location = SkillGroupsCanonicalLocation(bounds: [home.url("skills").path])

        let links = try SkillGroups.unresolvedLinks(in: home.url("skills").path, agent: .claudeCode, location: location)

        #expect(links == [
            SkillGroups.UnresolvedLink(name: "broken", agent: .claudeCode, reason: .broken),
            SkillGroups.UnresolvedLink(name: "loop", agent: .claudeCode, reason: .cycle),
            SkillGroups.UnresolvedLink(name: "outside", agent: .claudeCode, reason: .outside),
        ])
    }

    @Test func aSkillsFolderThatIsNotThereHasNoLinksAndOneThatCannotBeReadIsNotEmpty() throws {
        let home = try CleanupTempHome()
        try home.directory("skills/closed")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: home.url("skills/closed").path)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: home.url("skills/closed").path
            )
        }
        let location = SkillGroupsCanonicalLocation(bounds: [home.url("skills").path])

        let absent = try SkillGroups.unresolvedLinks(in: home.url("skills/absent").path, agent: nil, location: location)
        #expect(absent.isEmpty)
        #expect(throws: Refusal.unreadable) {
            try SkillGroups.unresolvedLinks(in: home.url("skills/closed").path, agent: nil, location: location)
        }
    }

    private func skill(_ name: String, agent: AIToolsAgent?, folder: String, isLink: Bool = false) -> AIToolsSkill {
        AIToolsSkill(name: name, agent: agent, origin: nil, folder: folder, isLink: isLink)
    }
}
