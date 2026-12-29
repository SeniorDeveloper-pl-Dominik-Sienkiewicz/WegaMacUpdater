import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

/// The skills, agents and hook events of an installed copy, told from its folder layout.
@Suite("Counting what a plugin contains")
struct ClaudePluginContentsTests {
    private static let install = ".claude/plugins/cache/sample-tools/formatter/1.9.0"

    @Test func skillsAgentsAndHookEventsAreCountedByTheLayout() throws {
        let fixture = try ClaudeProfileFixture.standard("contents")
        defer { fixture.tearDown() }
        for stray in ["skills/notes.md", "skills/draft/README.md", "skills/deep/er/SKILL.md", "agents/readme.txt",
                      "agents/folder.md/inside.md", "agents/._agent-1.md"] {
            try fixture.write("", to: "\(Self.install)/\(stray)")
        }

        #expect(Self.count(fixture) == AIToolsContents(skills: 22, agents: 3, hooks: 2))

        for part in ["skills", "agents", "hooks", ".claude-plugin"] {
            try fixture.remove("\(Self.install)/\(part)")
        }
        #expect(Self.count(fixture) == AIToolsContents(skills: 0, agents: 0, hooks: 0))
    }

    @Test func aCountThatCannotBeToldIsUnknownAndNeverZero() throws {
        let fixture = try ClaudeProfileFixture.standard("unknown-contents")
        defer { fixture.tearDown() }
        let manifest = "\(Self.install)/.claude-plugin/plugin.json"
        let hooks = "\(Self.install)/hooks/hooks.json"
        let noSkills = AIToolsContents(skills: nil, agents: 3, hooks: 2)
        let noAgents = AIToolsContents(skills: 22, agents: nil, hooks: 2)
        let noHooks = AIToolsContents(skills: 22, agents: 3, hooks: nil)

        for (text, expected) in [
            (#"{ "skills": "./more" }"#, noSkills),
            (#"{ "agents": ["./a.md"] }"#, noAgents),
            (#"{ "hooks": { "Stop": [] } }"#, noHooks),
            (#"{ "name": "formatter", "skills": null, "commands": "./c" }"#, AIToolsContents(skills: 22, agents: 3, hooks: 2)),
            ("{ \"name\": ", .unknown),
            ("[]", .unknown),
        ] {
            try fixture.write(text, to: manifest)
            #expect(Self.count(fixture) == expected, "\(text)")
        }
        try fixture.write("{}", to: manifest)

        for damaged in ["{ \"hooks\": ", "{}", #"{ "hooks": [] }"#] {
            try fixture.write(damaged, to: hooks)
            #expect(Self.count(fixture) == noHooks, "\(damaged)")
        }
        try fixture.write(#"{ "hooks": { "PreToolUse": [], "Stop": [] } }"#, to: hooks)

        let outside = fixture.home.appendingPathComponent("elsewhere")
        try fixture.write("", to: "elsewhere/SKILL.md")
        try fixture.link("\(Self.install)/skills/linked", to: outside)
        #expect(Self.count(fixture) == noSkills, "a skill that leads out of the install")
        try fixture.remove("\(Self.install)/skills/linked")
        try fixture.setPermissions(0, at: "\(Self.install)/agents")
        #expect(Self.count(fixture) == noAgents, "a folder Wega may not read")

        let files = ClaudeProfileFiles(home: fixture.home)
        for path in [nil, fixture.home.appendingPathComponent(".claude/plugins/gone").path, outside.path] {
            #expect(ClaudePluginContents.count(at: path, files: files) == .unknown, "\(path ?? "no folder")")
        }
    }

    private static func count(_ fixture: ClaudeProfileFixture) -> AIToolsContents {
        ClaudePluginContents.count(
            at: fixture.home.appendingPathComponent(install).path,
            files: ClaudeProfileFiles(home: fixture.home)
        )
    }
}
