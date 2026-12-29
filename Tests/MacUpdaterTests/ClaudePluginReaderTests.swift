import Foundation
import Synchronization
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

/// One check of a whole profile. Each test has a home folder of its own.
@Suite("Reading the whole Claude Code profile")
struct ClaudePluginReaderTests {
    private static let list = ".claude/plugins/installed_plugins.json"
    private static let catalogList = ".claude/plugins/known_marketplaces.json"
    private static let settings = ".claude/settings.json"
    private static let marketplaces = ".claude/plugins/marketplaces"
    private static let time = Date(timeIntervalSince1970: 1_798_539_240)
    private static let copied = "2026-12-11T00:00:00.000Z"
    private static let copiedAt = Date(timeIntervalSince1970: 1_796_947_200)

    @Test func zeroPluginsIsAValidListWithoutUserInstallsOrAMissingListWithTheCommand() async throws {
        let fixture = try ClaudeProfileFixture("zero")
        defer { fixture.tearDown() }
        try fixture.write("{}", to: Self.settings)

        #expect(try await Self.outcome(fixture, commandFound: false) == .notFound)
        #expect(try await Self.outcome(fixture, commandFound: true) == .result(Self.empty()))

        try fixture.write(#"{ "version": 2, "plugins": {} }"#, to: Self.list)
        #expect(try await Self.outcome(fixture, commandFound: false) == .result(Self.empty()))

        try fixture.write(#"{ "version": 2, "plugins": { "a@b": [{ "scope": "project" }] } }"#, to: Self.list)
        #expect(try await Self.outcome(fixture, commandFound: false) == .result(Self.empty(otherScopeCount: 1)))
    }

    private struct DamagedList {
        let name: String
        let failure: AIToolsCheckFailure
        let damage: (ClaudeProfileFixture) throws -> Void
    }

    @Test func aListThatCannotBeReadIsAFailureAndNeverZeroPlugins() async throws {
        let valid = #"{ "version": 2, "plugins": {} }"#
        let cases = [
            DamagedList(name: "no JSON", failure: .damagedData) { try $0.write("{ ", to: Self.list) },
            DamagedList(name: "unknown format", failure: .damagedData) {
                try $0.write(#"{ "version": 3, "plugins": {} }"#, to: Self.list)
            },
            DamagedList(name: "folder", failure: .damagedData) { try $0.write("", to: "\(Self.list)/inside") },
            DamagedList(name: "circle of links", failure: .damagedData) {
                try $0.link(Self.list, to: $0.home.appendingPathComponent(Self.list))
            },
            DamagedList(name: "closed file", failure: .noPermission) {
                try $0.write(valid, to: Self.list)
                try $0.setPermissions(0, at: Self.list)
            },
            DamagedList(name: "closed folder", failure: .noPermission) {
                try $0.write(valid, to: Self.list)
                try $0.setPermissions(0, at: ".claude")
            },
        ]
        for row in cases {
            let fixture = try ClaudeProfileFixture("unreadable")
            defer { fixture.tearDown() }
            try row.damage(fixture)
            for commandFound in [true, false] {
                #expect(try await Self.outcome(fixture, commandFound: commandFound) == .failed(row.failure), "\(row.name)")
            }
        }
    }

    @Test func aCheckAnswersFromEveryFileAndLeavesTheWholeProfileAsItWas() async throws {
        let fixture = try ClaudeProfileFixture.standard("whole")
        defer { fixture.tearDown() }
        let before = fixture.fingerprint()

        let result = try await Self.result(fixture)
        let known = await Self.reader(fixture).knownCatalogs()

        #expect(fixture.fingerprint() == before)
        #expect(result.checkedAt == Self.time)
        #expect(result.plugins.map(\.displayName) == ["formatter", "notes", "reviewer"])
        #expect(result.plugins.map(\.comparison) == [.newer, .noData(.installedVersionUnknown), .equal])
        #expect(result.plugins.map(\.isEnabled) == [true, true, false])
        #expect(result.plugins.map(\.evidence.catalogDate) == Array(repeating: Self.copiedAt, count: 3))
        #expect(result.plugins.first?.contents == AIToolsContents(skills: 22, agents: 3, hooks: 2))
        #expect(result.plugins.first?.installedVersion == "1.9.0")
        #expect(result.catalogs.map(\.name) == ["desk-folder", "sample-tools"])
        #expect(result.catalogs.map(\.isReadable) == [true, true], "a catalog that is not opened is not damaged")
        #expect(result.catalogs.map(\.autoUpdate) == [nil, true])
        #expect(result.catalogs.map(\.refreshBlock) == [.folderOnThisMac, nil])
        #expect(result.catalogs.last?.source == "github.com/example/sample-tools")
        #expect(result.catalogs.last?.copiedAt == Self.copiedAt)
        #expect(result.isCatalogListReadable)
        #expect(result.otherScopeCount == 1)
        #expect(result.otherScopesAreProjectsOnly)
        #expect(known == [
            AIToolsKnownCatalog(name: "desk-folder", refreshBlock: .folderOnThisMac),
            AIToolsKnownCatalog(name: "sample-tools", refreshBlock: nil),
        ])
    }

    @Test func oldCacheCopiesAndCatalogEntriesThatAreNotInstalledGiveNoRow() async throws {
        let fixture = try ClaudeProfileFixture.standard("one")
        defer { fixture.tearDown() }
        let folder = fixture.home.appendingPathComponent(".claude/plugins/cache/sample-tools/formatter/1.9.0").path
        try fixture.write(Self.installs(["formatter@sample-tools": [Self.install(version: "1.9.0", path: folder)]]), to: Self.list)

        let result = try await Self.result(fixture)

        #expect(result.plugins.map(\.displayName) == ["formatter"])
        #expect(result.newerCount == 1)
        #expect(result.attentionCount == 0)
    }

    @Test func oneDamagedFileTouchesOnlyTheValuesThatDependOnIt() async throws {
        let fixture = try ClaudeProfileFixture("damage")
        defer { fixture.tearDown() }
        let names = ["bad", "good", "nowhere", "relative"]
        try fixture.write(
            Self.installs(Dictionary(uniqueKeysWithValues: names.map { ("tool@\($0)", [Self.install(version: "1.0.0")]) })),
            to: Self.list
        )
        try Self.catalog(fixture, "good", #"{ "plugins": [{ "name": "tool", "source": {}, "version": "2.0.0" }] }"#)
        try Self.catalog(fixture, "bad", "{ ")
        try Self.catalogList(fixture, [
            "good": Self.folder(fixture, "good"), "bad": Self.folder(fixture, "bad"),
            "nowhere": nil, "relative": "plugins/marketplaces/good",
        ])
        try fixture.write(#"{ "enabledPlugins": { "tool@good": true, "tool@bad": false } }"#, to: Self.settings)

        let whole = try await Self.result(fixture)
        #expect(whole.plugins.map(\.comparison) == [
            .noData(.catalogDamaged), .newer, .noData(.catalogDamaged), .noData(.catalogDamaged),
        ])
        #expect(whole.catalogs.map(\.isReadable) == [false, true, false, false])
        #expect(whole.plugins.map(\.evidence.catalogDate) == Array(repeating: Self.copiedAt, count: 4))
        #expect(whole.plugins.map(\.isEnabled) == [false, true, nil, nil])

        try fixture.remove(Self.settings)
        let withoutSettings = try await Self.result(fixture)
        #expect(withoutSettings.catalogs.map(\.autoUpdate) == Array(repeating: true, count: 4))
        #expect(withoutSettings.plugins.map(\.isEnabled) == Array(repeating: nil, count: 4))

        for damage in ["{ ", nil] {
            if let damage {
                try fixture.write(damage, to: Self.settings)
            } else {
                try fixture.remove(Self.settings)
                try fixture.write("", to: "\(Self.settings)/inside")
            }
            let damaged = try await Self.result(fixture)
            #expect(damaged.plugins.map(\.comparison) == whole.plugins.map(\.comparison))
            #expect(damaged.catalogs.map(\.autoUpdate) == Array(repeating: nil, count: 4), "the file could override the list")
        }

        try fixture.write("[", to: Self.catalogList)
        let withoutList = try await Self.result(fixture)
        #expect(withoutList.plugins.map(\.comparison) == Array(repeating: .noData(.catalogListDamaged), count: 4))
        #expect(withoutList.catalogs.isEmpty)
        #expect(!withoutList.isCatalogListReadable)
        #expect(await Self.reader(fixture).knownCatalogs().isEmpty)

        try fixture.setPermissions(0, at: Self.catalogList)
        #expect(try await Self.result(fixture).isCatalogListReadable == false)

        try fixture.remove(Self.catalogList)
        let noList = try await Self.result(fixture)
        #expect(noList.plugins.map(\.comparison) == Array(repeating: .noData(.catalogUnknown), count: 4))
        #expect(noList.isCatalogListReadable)
    }

    @Test func aCatalogOutsideTheProfileAndAnUnknownOneEachGiveTheirOwnReason() async throws {
        let fixture = try ClaudeProfileFixture("outside")
        defer { fixture.tearDown() }
        try fixture.write(
            Self.installs(["tool@away": [Self.install(version: "1.0.0")], "tool@gone": [Self.install(version: "1.0.0")]]),
            to: Self.list
        )
        try fixture.write(
            #"{ "plugins": [{ "name": "tool", "source": {}, "version": "2.0.0" }] }"#,
            to: "elsewhere/.claude-plugin/marketplace.json"
        )
        try Self.catalogList(fixture, ["away": fixture.home.appendingPathComponent("elsewhere").path])

        let result = try await Self.result(fixture)

        #expect(result.plugins.map(\.comparison) == [.noData(.catalogOutsideProfile), .noData(.catalogUnknown)])
        #expect(result.plugins.map(\.evidence.catalogDate) == [Self.copiedAt, nil])
        #expect(result.plugins.map(\.evidence.offered) == [nil, nil])
        #expect(result.catalogs.map(\.isReadable) == [true])
    }

    @Test func severalEntriesOfOnePluginGiveOneRow() async throws {
        let fixture = try ClaudeProfileFixture("entries")
        defer { fixture.tearDown() }
        let folders = ["one", "two"].map { fixture.home.appendingPathComponent(".claude/plugins/cache/\($0)").path }
        for name in ["one", "two"] {
            try fixture.write("", to: ".claude/plugins/cache/\(name)/agents/helper.md")
        }
        try fixture.write(
            Self.installs([
                "apart@c": folders.map { Self.install(version: "1.0.0", path: $0) },
                "together@c": [Self.install(version: "1.0.0", path: folders[0]), Self.install(version: "1.0.0", path: folders[0])],
                "versions@c": [Self.install(version: "1.0.0", path: folders[0]), Self.install(version: "1.1.0", path: folders[0])],
            ]),
            to: Self.list
        )

        let result = try await Self.result(fixture)

        #expect(result.plugins.map(\.displayName) == ["apart", "together", "versions"])
        #expect(result.plugins.map(\.contents) == [
            .unknown, AIToolsContents(skills: 0, agents: 1, hooks: 0), AIToolsContents(skills: 0, agents: 1, hooks: 0),
        ])
        #expect(result.plugins.map(\.installedVersion) == ["1.0.0", "1.0.0", nil])
        #expect(result.plugins.last?.comparison == .noData(.entriesDifferInVersion))
    }

    @Test func oneLogLineOfAFinishedCheckHoldsNoNamePathOrContentAndACancelledOneLogsNothing() async throws {
        let fixture = try ClaudeProfileFixture.standard("log")
        defer { fixture.tearDown() }
        try fixture.write(
            Self.installs([
                "formatter@sample-tools": [Self.install(version: "1.9.0")],
                "secret-tool": [Self.install(version: "7.7.7")],
            ]),
            to: Self.list
        )
        let lines = Mutex<[String]>([])
        let reader = ClaudePluginReader(home: fixture.home) { line in lines.withLock { $0.append(line) } }

        let outcome = try await reader.check(commandFound: true, at: Self.time)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.check(commandFound: true, at: Self.time)
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }

        let line = "Claude Code plugin check: 2 plugins, 1 newer, 1 damaged entries"
        #expect(lines.withLock { $0 } == [line])
        #expect(AIToolsCheckLog.line(for: outcome) == line)
        guard case .result(let result) = outcome else { return }
        #expect(result.plugins.last?.comparison == .noData(.incompleteEntry))
        #expect(result.plugins.last?.installedVersion == "7.7.7")
        #expect(AIToolsCheckLog.line(for: .notFound) == "Claude Code plugin check: not found")
        #expect(AIToolsCheckLog.line(for: .failed(.noPermission)) == "Claude Code plugin check: no permission")
        #expect(AIToolsCheckLog.line(for: .failed(.damagedData)) == "Claude Code plugin check: damaged data")
    }

    @Test func aPathInAKeyACatalogNameOrAVersionNeverReachesTheSavedFile() async throws {
        let fixture = try ClaudeProfileFixture("paths")
        defer { fixture.tearDown() }
        let secret = "/Users/anna/secret-project"
        try fixture.write(
            Self.installs([
                "good@good-catalog": [Self.install(version: "1.0.0")],
                "versioned@good-catalog": [Self.install(version: "\(secret)/1.0.0")],
                "\(secret)/tool": [Self.install(version: "1.0.0")],
                "\(secret)/other@good-catalog": [["version": "~/secret-project/2.0.0"]],
                "lost@\(secret)": [["scope": "project"]],
            ]),
            to: Self.list
        )
        try Self.catalog(fixture, "good-catalog", """
            { "plugins": [
                { "name": "good", "source": {}, "version": "2.0.0" },
                { "name": "versioned", "source": "./plugins/versioned", "version": "~/secret-project/3.0.0" }
            ] }
            """)
        try fixture.write(
            #"{ "version": "file:///Users/anna/secret-project/4.0.0" }"#,
            to: "\(Self.marketplaces)/good-catalog/plugins/versioned/.claude-plugin/plugin.json"
        )
        try Self.catalogList(fixture, ["good-catalog": Self.folder(fixture, "good-catalog"), "\(secret)/catalog": nil])
        let file = fixture.home.appendingPathComponent("saved.json")
        let store = AIToolsSavedResult(io: FileScanSnapshotIO(fileURL: file))

        let result = try await Self.result(fixture)
        store.save(result)
        let saved = try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "\\/", with: "/")

        for part in ["secret", "anna", "Users", "~", "file:"] {
            #expect(!saved.contains(part), "\(part)")
        }
        #expect(store.load() == result)
        #expect(result.plugins.map(\.displayName) == ["other@good-catalog", "tool", "good", "lost@", "versioned"])
        #expect(result.plugins.first { $0.displayName == "good" }?.comparison == .newer)
        #expect(result.plugins.first { $0.displayName == "versioned" }?.comparison == .noData(.noVersionOnEitherSide))
        #expect(result.catalogs.map(\.name) == ["good-catalog"])
        #expect(result.isCatalogListReadable)
    }

    @Test func onlyACopyWithAGitFolderCountsAsAGitClone() async throws {
        let fixture = try ClaudeProfileFixture("clone")
        defer { fixture.tearDown() }
        let listed = #"{ "plugins": [] }"#
        for name in ["cloned", "stamped", "file", "linked"] {
            try Self.catalog(fixture, name, listed)
        }
        try Self.catalog(fixture, "broken", "{ ")
        for name in ["cloned", "broken"] {
            try fixture.write("ref: refs/heads/main", to: "\(Self.marketplaces)/\(name)/.git/HEAD")
        }
        try fixture.write("0123456789012345678901234567890123456789", to: "\(Self.marketplaces)/stamped/.gcs-sha")
        try fixture.write("gitdir: elsewhere", to: "\(Self.marketplaces)/file/.git")
        try fixture.write("ref: refs/heads/main", to: "elsewhere/.git/HEAD")
        try fixture.link("\(Self.marketplaces)/linked/.git", to: fixture.home.appendingPathComponent("elsewhere/.git"))
        var folders: [String: String?] = [
            "away": fixture.home.appendingPathComponent("elsewhere").path, "nowhere": nil,
            "missing": Self.folder(fixture, "missing"),
        ]
        for name in ["broken", "cloned", "file", "linked", "stamped"] {
            folders[name] = Self.folder(fixture, name)
        }
        try Self.catalogList(fixture, folders)

        let catalogs = try await Self.result(fixture).catalogs

        #expect(catalogs.map(\.name) == ["away", "broken", "cloned", "file", "linked", "missing", "nowhere", "stamped"])
        #expect(catalogs.filter(\.isCopyGitClone).map(\.name) == ["broken", "cloned"])
    }

    @Test func aCatalogWhoseFolderIsGoneIsNotReadableAndKeepsItsDate() async throws {
        let fixture = try ClaudeProfileFixture("gone")
        defer { fixture.tearDown() }
        try Self.catalog(fixture, "kept", #"{ "plugins": [] }"#)
        try Self.catalogList(fixture, ["gone": Self.folder(fixture, "gone"), "kept": Self.folder(fixture, "kept")])

        let catalogs = try await Self.result(fixture).catalogs

        #expect(catalogs.map(\.name) == ["gone", "kept"])
        #expect(catalogs.map(\.isReadable) == [false, true])
        #expect(catalogs.map(\.copiedAt) == [Self.copiedAt, Self.copiedAt])
    }

    // MARK: - helpers

    private static func reader(_ fixture: ClaudeProfileFixture) -> ClaudePluginReader {
        ClaudePluginReader(home: fixture.home) { _ in }
    }

    private static func outcome(_ fixture: ClaudeProfileFixture, commandFound: Bool = true) async throws -> AIToolsCheckOutcome {
        try await reader(fixture).check(commandFound: commandFound, at: time)
    }

    private static func result(_ fixture: ClaudeProfileFixture) async throws -> AIToolsCheckResult {
        let outcome = try await outcome(fixture)
        guard case .result(let result) = outcome else {
            Issue.record("no result: \(outcome)")
            throw CancellationError()
        }
        return result
    }

    private static func empty(otherScopeCount: Int = 0) -> AIToolsCheckResult {
        AIToolsCheckResult(
            checkedAt: time, plugins: [], catalogs: [], isCatalogListReadable: true,
            otherScopeCount: otherScopeCount, otherScopesAreProjectsOnly: true
        )
    }

    private static func install(version: String, path: String? = nil) -> [String: String] {
        var install = ["scope": "user", "version": version]
        install["installPath"] = path
        return install
    }

    private static func installs(_ plugins: [String: [[String: String]]]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: ["version": 2, "plugins": plugins] as [String: Any])
        return String(decoding: data, as: UTF8.self)
    }

    private static func folder(_ fixture: ClaudeProfileFixture, _ catalog: String) -> String {
        fixture.home.appendingPathComponent("\(marketplaces)/\(catalog)").path
    }

    private static func catalog(_ fixture: ClaudeProfileFixture, _ name: String, _ content: String) throws {
        try fixture.write(content, to: "\(marketplaces)/\(name)/.claude-plugin/marketplace.json")
    }

    /// A list of GitHub catalogs with automatic updates on, each with the folder of its copy.
    private static func catalogList(_ fixture: ClaudeProfileFixture, _ folders: [String: String?]) throws {
        let records = folders.mapValues { folder in
            var record: [String: Any] = [
                "source": ["source": "github", "repo": "example/tools"], "lastUpdated": copied, "autoUpdate": true,
            ]
            record["installLocation"] = folder
            return record
        }
        let data = try JSONSerialization.data(withJSONObject: records)
        try fixture.write(String(decoding: data, as: UTF8.self), to: catalogList)
    }
}
