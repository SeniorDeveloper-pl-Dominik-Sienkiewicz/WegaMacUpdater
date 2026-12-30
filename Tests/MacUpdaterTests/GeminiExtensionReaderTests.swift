import Foundation
import Testing
@testable import MacUpdaterCore

/// Every test has a home folder of its own with the files Gemini CLI keeps.
@Suite("Reading the extensions of Gemini CLI")
struct GeminiExtensionReaderTests {
    private static let root = ".gemini/extensions"

    @Test func noGeminiFolderIsNotFound() async throws {
        let home = try CleanupTempHome()
        try home.directory(".gemini")

        #expect(await GeminiExtensionReader(home: home.home).read() == .notFound)
    }

    @Test func anExtensionIsListedWithWhatItBrings() async throws {
        let home = try CleanupTempHome()
        try install(in: home, "tool", manifest: """
        {"name":"tool","version":"1.2.0","contextFileName":["A.md","B.md","missing.md","../../out.md"],
         "mcpServers":{"one":{"env":{"K":"v"}},"two":{}}}
        """)
        try home.file("\(Self.root)/tool/A.md", text: "a")
        try home.file("\(Self.root)/tool/B.md", text: "b")
        try home.file("\(Self.root)/out.md", text: "o")
        try home.file("\(Self.root)/tool/commands/deploy.toml", text: "")
        try home.file("\(Self.root)/tool/commands/git/commit.toml", text: "")
        try home.file("\(Self.root)/tool/commands/readme.md", text: "")
        try home.file("\(Self.root)/tool/skills/audit/SKILL.md", text: "")
        try home.file("\(Self.root)/tool/skills/notes/README.md", text: "")
        try home.file("\(Self.root)/tool/hooks/hooks.json", text: """
        {"hooks":{"BeforeTool":[{"hooks":[{},{}]}],"SessionStart":[{"matcher":"x","hooks":[{}]}]}}
        """)

        let list = try await list(in: home)

        #expect(list == GeminiExtensionList(extensions: [GeminiExtension(
            name: "tool", version: "1.2.0", install: .localCopy, isEnabled: true,
            contents: GeminiExtensionContents(mcpServers: 2, commands: 2, contextFiles: 2, hooks: 3, skills: 1)
        )], unreadableCount: 0))
    }

    @Test func anExtensionThatBringsNothingCountsZeroAndTakesGeminiMd() async throws {
        let home = try CleanupTempHome()
        try install(in: home, "bare")
        try install(in: home, "context")
        try home.file("\(Self.root)/context/GEMINI.md", text: "c")

        let list = try await list(in: home)

        #expect(list.extensions.map(\.contents) == [
            GeminiExtensionContents(mcpServers: 0, commands: 0, contextFiles: 0, hooks: 0, skills: 0),
            GeminiExtensionContents(mcpServers: 0, commands: 0, contextFiles: 1, hooks: 0, skills: 0),
        ])
    }

    @Test func aDamagedPartIsUnknownAndNotZero() async throws {
        let home = try CleanupTempHome()
        try install(in: home, "tool", manifest: #"{"name":"tool","version":"1","mcpServers":7,"contextFileName":7}"#)
        try home.file("\(Self.root)/tool/hooks/hooks.json", text: "{")

        let contents = try #require(try await list(in: home).extensions.first).contents

        #expect(contents.mcpServers == nil)
        #expect(contents.hooks == nil)
        #expect(contents.contextFiles == nil)
    }

    @Test(arguments: [
        (#"{"type":"git","source":"https://user:pass@example.com/a/b"}"#, GeminiExtensionInstall.git),
        (#"{"type":"github-release","source":"a/b","releaseTag":"v1"}"#, .release),
        (#"{"type":"local","source":"/somewhere"}"#, .localCopy),
        (#"{"type":"other","source":"x"}"#, .unknown),
        ("{", .unknown),
    ])
    func theInstallRecordTellsHowItCame(record: String, install expected: GeminiExtensionInstall) async throws {
        let home = try CleanupTempHome()
        try install(in: home, "tool")
        try home.file("\(Self.root)/tool/.gemini-extension-install.json", text: record)

        #expect(try await list(in: home).extensions.map(\.install) == [expected])
    }

    @Test func withoutAnInstallRecordNeitherTheOriginNorTheStateIsKnown() async throws {
        let home = try CleanupTempHome()
        try home.file("\(Self.root)/tool/gemini-extension.json", text: #"{"name":"tool","version":"1"}"#)

        let found = try #require(try await list(in: home).extensions.first)

        #expect(found.install == .unknown)
        #expect(found.isEnabled == nil)
    }

    @Test func aLinkedExtensionIsReadFromTheFolderItPointsTo() async throws {
        let home = try CleanupTempHome()
        let source = try home.directory("dev/linked")
        try home.file("dev/linked/gemini-extension.json", text: #"{"name":"linked","version":"0.1.0"}"#)
        try link(in: home, "linked", to: source.path)

        let found = try #require(try await list(in: home).extensions.first)

        #expect(found.name == "linked")
        #expect(found.version == "0.1.0")
        #expect(found.install == .link)
    }

    @Test(arguments: ["/private/etc", "relative/folder", "/nowhere/at/all"])
    func aLinkThatLeadsOutsideTheHomeOrNowhereCostsOnlyItself(source: String) async throws {
        let home = try CleanupTempHome()
        try install(in: home, "good")
        try link(in: home, "bad", to: source)

        let list = try await list(in: home)

        #expect(list.extensions.map(\.name) == ["good"])
        #expect(list.unreadableCount == 1)
    }

    @Test func aLinkIntoAProtectedPlaceIsNotFollowed() async throws {
        let home = try CleanupTempHome()
        try home.file("Documents/ext/gemini-extension.json", text: #"{"name":"hidden","version":"1"}"#)
        try home.symlink("dev", to: home.url("Documents").path)
        try link(in: home, "direct", to: home.url("Documents/ext").path)
        try link(in: home, "through", to: home.url("dev/ext").path)

        let list = try await list(in: home)

        #expect(list == GeminiExtensionList(extensions: [], unreadableCount: 2))
    }

    @Test func contextFilesAreCountedOncePerFileWithoutReadingThem() async throws {
        let home = try CleanupTempHome()
        try install(in: home, "tool", manifest: """
        {"name":"tool","version":"1","contextFileName":["A.md","A.md","./A.md","docs","docs/B.md","closed.md","gone.md"]}
        """)
        try home.file("\(Self.root)/tool/A.md", text: "a")
        try home.file("\(Self.root)/tool/docs/B.md", text: "b")
        let closed = try home.file("\(Self.root)/tool/closed.md", text: "c")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)

        #expect(try await list(in: home).extensions.map(\.contents.contextFiles) == [3])
    }

    @Test(arguments: [true, false])
    func contextFilesThatCannotBeCheckedLeaveTheNumberUnknown(tooMany: Bool) async throws {
        let home = try CleanupTempHome()
        let names = tooMany ? (0...100).map { "\($0).md" } : ["closed/A.md"]
        let listed = names.map { "\"\($0)\"" }.joined(separator: ",")
        try install(in: home, "tool", manifest: "{\"name\":\"tool\",\"version\":\"1\",\"contextFileName\":[\(listed)]}")
        let closed = try home.directory("\(Self.root)/tool/closed")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed.path) }

        #expect(try await list(in: home).extensions.map(\.contents.contextFiles) == [nil])
    }

    @Test func contextFilesTheGuardRefusesLeaveTheNumberUnknown() async throws {
        let home = try CleanupTempHome()
        try install(in: home, "tool")
        try home.file("\(Self.root)/tool/GEMINI.md", text: "c")
        // No startup disk among the mounts, as for a home folder on another volume.
        let elsewhere = ProtectedLocationGuard(home: home.home, mounts: FixedMountTable([]))

        let outcome = await GeminiExtensionReader(home: home.home, protectedLocations: elsewhere).read()

        guard case .read(let list) = outcome else {
            Issue.record("expected a list, got \(outcome)")
            return
        }
        #expect(list.extensions.map(\.contents.contextFiles) == [nil])
    }

    @Test func aDamagedExtensionCostsOnlyItself() async throws {
        let home = try CleanupTempHome()
        try install(in: home, "good")
        try install(in: home, "broken", manifest: "{")
        try install(in: home, "noversion", manifest: #"{"name":"noversion"}"#)
        try install(in: home, "badname", manifest: #"{"name":"a b","version":"1"}"#)
        try install(in: home, "twin", manifest: #"{"name":"good","version":"9"}"#)
        try home.directory("\(Self.root)/empty")
        try home.directory("\(Self.root)/good.lock")
        try home.file("\(Self.root)/stray.txt", text: "x")

        let list = try await list(in: home)

        #expect(list.extensions.map(\.name) == ["good"])
        #expect(list.extensions.map(\.version) == ["1.0.0"])
        #expect(list.unreadableCount == 5)
    }

    @Test(arguments: [
        ([String](), true as Bool?),
        (["HOME/*"], true),
        (["!HOME/*"], false),
        (["!HOME/"], false),
        (["!/*"], false),
        (["!HOME/*", "HOME/*"], true),
        (["HOME/*", "!HOME/work/*"], true),
        (["!HOME/*", "HOME/work/*"], false),
        (["!HOME/work/*"], true),
        (["HOME/*", "!HOME/w*k/*"], nil),
    ])
    func enabledIsTheAnswerForTheHomeFolder(rules: [String], isEnabled: Bool?) async throws {
        let home = try CleanupTempHome()
        try install(in: home, "tool")
        let written = rules.map { "\"\($0.replacingOccurrences(of: "HOME", with: home.home.path))\"" }
        try home.file(
            "\(Self.root)/extension-enablement.json",
            text: #"{"tool":{"overrides":[\#(written.joined(separator: ","))]}}"#
        )

        #expect(try await list(in: home).extensions.map(\.isEnabled) == [isEnabled])
    }

    @Test func aDamagedEnablementFileLeavesTheStateUnknown() async throws {
        let home = try CleanupTempHome()
        try install(in: home, "tool")
        try home.file("\(Self.root)/extension-enablement.json", text: "[")

        #expect(try await list(in: home).extensions.map(\.isEnabled) == [nil])
    }

    private func install(in home: CleanupTempHome, _ folder: String, manifest: String? = nil) throws {
        try home.file(
            "\(Self.root)/\(folder)/.gemini-extension-install.json",
            text: #"{"type":"local","source":"/somewhere"}"#
        )
        try home.file(
            "\(Self.root)/\(folder)/gemini-extension.json",
            text: manifest ?? #"{"name":"\#(folder)","version":"1.0.0"}"#
        )
    }

    private func link(in home: CleanupTempHome, _ name: String, to source: String) throws {
        try home.file(
            "\(Self.root)/\(name)/.gemini-extension-install.json",
            text: #"{"type":"link","source":"\#(source)"}"#
        )
    }

    private func list(in home: CleanupTempHome) async throws -> GeminiExtensionList {
        let outcome = await GeminiExtensionReader(home: home.home).read()
        guard case .read(let list) = outcome else {
            Issue.record("expected a list, got \(outcome)")
            return GeminiExtensionList(extensions: [], unreadableCount: 0)
        }
        return list
    }
}
