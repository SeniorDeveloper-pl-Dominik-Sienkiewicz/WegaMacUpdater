import Foundation
import Testing
@testable import MacUpdaterCore

/// What an update of a plugin would change, told from the installed folder and the target folder.
@Suite("Comparing the installed content of a plugin with the target content")
struct ContentComparisonTests {
    private typealias Change = AIToolsContentChange

    private static let skill = "skills/review/SKILL.md"

    @Test func aNewHookAndAChangedServerGiveSeparateWarnings() throws {
        let fixture = try Fixture(
            both: [Self.skill: "Review."],
            installed: [".mcp.json": #"{"mcpServers":{"search":{"command":"search","args":["--a"]}}}"#],
            target: [
                ".mcp.json": #"{"mcpServers":{"search":{"command":"search","args":["--b"]}}}"#,
                "hooks/hooks.json": #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#,
            ]
        )

        #expect(try fixture.compare() == AIToolsContentChanges(changes: [
            Change(part: .hook, kind: .added, name: "Stop"),
            Change(part: .mcpServer, kind: .changed, name: "search"),
        ], isComplete: true))
    }

    @Test func equalContentHasNoChangeAlsoBesideTheClientsOwnMarks() throws {
        let fixture = try Fixture(
            both: [
                Self.skill: "---\nallowed-tools: Read\n---\nReview.",
                "hooks/hooks.json": #"{"hooks":{"Stop":[]}}"#,
            ],
            installed: [
                ".in_use/1": "", ".orphaned_at": "1", ".DS_Store": "a",
                ".claude-plugin/plugin.json": #"{"name":"p","version":"1.0.0","description":"Old"}"#,
            ],
            target: [
                ".git/HEAD": "ref", "skills/.DS_Store": "b",
                ".claude-plugin/plugin.json": #"{"name":"p","version":"2.0.0","description":"New"}"#,
            ]
        )

        #expect(try fixture.compare() == AIToolsContentChanges(changes: [], isComplete: true))
    }

    @Test func filesAreSortedIntoScriptsHooksToolsAndInstructions() throws {
        let fixture = try Fixture(
            both: [Self.skill: "Review."],
            installed: ["lib/old.py": "1", "notes.txt": "1", "run": "#!/bin/sh\n1"],
            target: [
                "run": "#!/bin/sh\n2", "notes.txt": "2", "bin/helper": "x", "hooks/start": "x",
                "hooks/README.md": "x", "lib/native.node": "x",
            ]
        )

        #expect(try fixture.compare().changes == [
            Change(part: .script, kind: .removed, name: "lib/old.py"),
            Change(part: .script, kind: .changed, name: "run"),
            Change(part: .hook, kind: .added, name: "hooks/start"),
            Change(part: .tool, kind: .added, name: "bin/helper"),
            Change(part: .tool, kind: .added, name: "lib/native.node"),
            Change(part: .instruction, kind: .added, name: "hooks/README.md"),
            Change(part: .instruction, kind: .changed, name: "notes.txt"),
        ])
    }

    @Test func aHookOrAServerThatNamesAChangedScriptIsChangedToo() throws {
        let fixture = try Fixture(
            both: [
                "hooks/hooks.json": #"{"hooks":{"Stop":[{"hooks":[{"command":"\"${CLAUDE_PLUGIN_ROOT}/scripts/stop.sh\""}]}]}}"#,
                ".mcp.json": #"{"search":{"command":"node","args":["server.js"]}}"#,
            ],
            installed: ["scripts/stop.sh": "1", "server.js": "1"],
            target: ["scripts/stop.sh": "2", "server.js": "2"]
        )

        #expect(try fixture.compare().changes == [
            Change(part: .script, kind: .changed, name: "scripts/stop.sh"),
            Change(part: .script, kind: .changed, name: "server.js"),
            Change(part: .hook, kind: .changed, name: "Stop"),
            Change(part: .mcpServer, kind: .changed, name: "search"),
        ])
    }

    @Test func aHookIsChangedWhenCodeItMayReachIndirectlyIsNewOrChanged() throws {
        let hooks = [
            "hooks/hooks.json": #"{"hooks":{"Stop":[{"hooks":[{"command":"node ${CLAUDE_PLUGIN_ROOT}/dist/main.js"}]}]}}"#,
            "dist/main.js": "require('./part')",
            Self.skill: "---\nhooks:\n  Stop:\n    - command: ./start.sh\n---\nReview.",
        ]
        let changed = try Fixture(both: hooks, installed: ["dist/part.js": "1"], target: ["dist/part.js": "2"])
        let documented = try Fixture(both: hooks, installed: ["README.md": "1"], target: ["README.md": "2"])

        #expect(try changed.compare().changes.filter { $0.part == .hook } == [
            Change(part: .hook, kind: .changed, name: "Stop"),
            Change(part: .hook, kind: .changed, name: Self.skill),
        ])
        #expect(try documented.compare().changes.map(\.part) == [.instruction])
    }

    @Test func theManifestsOwnPlacesAndInlinePartsAreCompared() throws {
        let fixture = try Fixture(
            both: [Self.skill: "Review."],
            installed: [
                ".claude-plugin/plugin.json": #"{"hooks":"./config/h.json","mcpServers":["./config/m.json"]}"#,
                "config/h.json": #"{"hooks":{"Stop":[1]}}"#,
                "config/m.json": #"{"mcpServers":{"one":{"command":"a"}}}"#,
            ],
            target: [
                ".claude-plugin/plugin.json": #"""
                {"hooks":{"Stop":[2]},"mcpServers":{"two":{"command":"b"}},"lspServers":{"swift":{"command":"l"}},
                 "userConfig":{"token":{"type":"string"}},"commands":{"about":{"content":"c"}},
                 "experimental":{"monitors":[{"name":"watch","command":"w"}]}}
                """#,
                "settings.json": #"{"subagentStatusLine":{"command":"s"}}"#,
            ]
        )

        let result = try fixture.compare()

        #expect(result.isComplete)
        #expect(result.changes == [
            Change(part: .hook, kind: .changed, name: "Stop"),
            Change(part: .hook, kind: .added, name: "watch"),
            Change(part: .mcpServer, kind: .removed, name: "one"),
            Change(part: .mcpServer, kind: .added, name: "two"),
            Change(part: .tool, kind: .added, name: "swift"),
            Change(part: .instruction, kind: .added, name: "about"),
            Change(part: .access, kind: .added, name: "subagentStatusLine"),
            Change(part: .access, kind: .added, name: "token"),
        ])
    }

    @Test func allowancesAndHooksOfFrontmatterAreTold() throws {
        let fixture = try Fixture(
            installed: [
                Self.skill: "---\nallowed-tools: Read, Bash(git log:*)\n---\nReview.",
                "commands/go.md": "---\nallowed-tools:\n  - Write\n---\n",
                "agents/a.md": "---\ntools: Read\n---\n",
            ],
            target: [
                Self.skill: "---\nallowed-tools: [Read, \"Bash(git push:*)\"]\nhooks:\n  Stop:\n    - command: x\n---\nReview.",
                "commands/go.md": "---\nallowed-tools: Read\n---\n",
                "agents/a.md": "---\nname: a\n---\n",
            ]
        )

        #expect(try fixture.compare().changes.filter { $0.part == .access || $0.part == .hook } == [
            Change(part: .hook, kind: .added, name: Self.skill),
            Change(part: .access, kind: .added, name: "*"),
            Change(part: .access, kind: .removed, name: "Bash(git log:*)"),
            Change(part: .access, kind: .added, name: "Bash(git push:*)"),
            Change(part: .access, kind: .changed, name: "Read"),
            Change(part: .access, kind: .removed, name: "Write"),
        ])
    }

    @Test(arguments: [
        ("hooks/hooks.json", "{ \"hooks\": "),
        ("hooks/hooks.json", "{}"),
        (".mcp.json", "[]"),
        (".claude-plugin/plugin.json", "{ "),
        (".claude-plugin/plugin.json", #"{"hooks":"./missing.json"}"#),
        (".claude-plugin/plugin.json", #"{"mcpServers":"./bundle.mcpb"}"#),
        (".claude-plugin/plugin.json", #"{"hooks":"../installed/hooks.json"}"#),
        (".claude-plugin/plugin.json", #"{"channels":[{}]}"#),
        (".claude-plugin/plugin.json", #"{"dependencies":["other"]}"#),
        ("skills/review/SKILL.md", "---\nallowed-tools: Read\n"),
    ])
    func contentThatCannotBeUnderstoodIsIncomplete(path: String, text: String) throws {
        let fixture = try Fixture(both: ["kept.md": "x"], target: [path: text])

        #expect(try !fixture.compare().isComplete)
    }

    @Test func aFileThatCannotBeReadIsIncompleteAndIsNotCalledRemoved() throws {
        let fixture = try Fixture(both: ["kept.md": "x", "big.md": "x", "out.md": "x", "gone.md": "x", "dir/a.md": "x"])
        let target = fixture.home.url("target")
        let big = try FileHandle(forWritingTo: target.appending(path: "big.md"))
        try big.truncate(atOffset: 16 * 1024 * 1024 + 1)
        try big.close()
        for name in ["out.md", "gone.md", "dir"] {
            try FileManager.default.removeItem(at: target.appending(path: name))
        }
        try fixture.home.file("secret.md", text: "secret")
        try fixture.home.symlink("target/out.md", to: "../secret.md")
        try fixture.home.symlink("target/gone.md", to: "nothing")
        try fixture.home.symlink("target/dir", to: ".")

        #expect(try fixture.compare() == .unverified)
    }

    @Test func aSideWithoutAnyFileComparesNothing() throws {
        let fixture = try Fixture(installed: ["kept.md": "x"])
        try fixture.home.directory("target/skills")

        #expect(try fixture.compare() == .unverified)
    }

    @Test func contentOverTheLimitsIsIncomplete() throws {
        let fixture = try Fixture(both: ["a.md": "1234", "b.md": "1234"])

        #expect(try fixture.compare().isComplete)
        #expect(try !fixture.compare(limits: .init(entries: 1, bytes: 100)).isComplete)
        #expect(try !fixture.compare(limits: .init(entries: 10, bytes: 7)).isComplete)
    }

    private struct Fixture {
        let home: CleanupTempHome

        init(both: [String: String] = [:], installed: [String: String] = [:], target: [String: String] = [:]) throws {
            home = try CleanupTempHome()
            try home.directory("installed")
            try home.directory("target")
            for (side, own) in [("installed", installed), ("target", target)] {
                for (path, text) in both.merging(own, uniquingKeysWith: { _, own in own }) {
                    try home.file("\(side)/\(path)", text: text)
                }
            }
        }

        func compare(limits: ContentComparison.Limits = .standard) throws -> AIToolsContentChanges {
            let files = ClaudeProfileFiles(root: home.home)
            return ContentComparison.changes(
                from: try files.folder(at: home.url("installed").path),
                to: try files.folder(at: home.url("target").path),
                files: files,
                limits: limits
            )
        }
    }
}
