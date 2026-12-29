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
}
