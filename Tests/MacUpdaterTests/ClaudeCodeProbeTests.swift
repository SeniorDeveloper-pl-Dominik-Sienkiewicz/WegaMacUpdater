import Foundation
import Testing
@testable import MacUpdaterCore

/// Claude Code is on this Mac when its command can be run from a known place or its plugin list
/// exists. Every test has a home folder and places of its own.
@Suite("Finding Claude Code")
struct ClaudeCodeProbeTests {
    @Test func theFirstPlaceWithAnExecutableIsTheCommandAlsoWhenItIsALink() throws {
        let home = try CleanupTempHome()
        #expect(BinaryLocator.claudeCandidates(home: home.home).map(\.path) == [
            home.url(".local/bin/claude").path, "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
        ])

        let first = try home.file("first/claude")
        let tool = try home.file("versions/claude", executable: true)
        let second = try home.symlink("second/claude", to: tool.path)
        let third = try home.file("third/claude", executable: true)
        let locator = BinaryLocator(claudeCandidates: [first, second, third])
        #expect(locator.locateClaude() == second, "a file that cannot be run is passed over, a link is not")

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: first.path)
        #expect(locator.locateClaude() == first)
        #expect(BinaryLocator(claudeCandidates: [home.url("gone/claude")]).locateClaude() == nil)
    }

    @Test func theCommandAloneOrTheListAloneIsEnoughButABareProfileFolderIsNot() throws {
        let commandOnly = try CleanupTempHome()
        let command = try commandOnly.file(".local/bin/claude", executable: true)
        let foundByCommand = ClaudeCodeProbe(home: commandOnly.home).probe()
        #expect(foundByCommand == AIToolsProbe(command: command, listExists: false))
        #expect(foundByCommand.isFound)

        let listOnly = try CleanupTempHome()
        try listOnly.file(".claude/plugins/installed_plugins.json", text: "{}")
        let foundByList = ClaudeCodeProbe(home: listOnly.home, claudeCandidates: []).probe()
        #expect(foundByList == AIToolsProbe(command: nil, listExists: true))
        #expect(foundByList.isFound)

        let bare = try CleanupTempHome()
        try bare.file(".claude/settings.json", text: "{}")
        try bare.file(".claude/plugins/known_marketplaces.json", text: "{}")
        let notFound = ClaudeCodeProbe(home: bare.home, claudeCandidates: []).probe()
        #expect(notFound == AIToolsProbe(command: nil, listExists: false))
        #expect(!notFound.isFound)
    }

    @Test(arguments: [".claude/plugins/installed_plugins.json", ".claude/plugins", ".claude"])
    func aListThatMayNotBeReadCountsAsThere(closed: String) throws {
        let home = try CleanupTempHome()
        try home.file(".claude/plugins/installed_plugins.json", text: "{}")
        let probe = ClaudeCodeProbe(home: home.home, claudeCandidates: [])

        try home.withoutPermission(at: closed) {
            #expect(probe.probe().listExists)
        }
    }
}
