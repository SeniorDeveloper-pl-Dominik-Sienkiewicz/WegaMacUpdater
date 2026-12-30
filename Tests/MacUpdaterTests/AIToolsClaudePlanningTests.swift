import Foundation
import Synchronization
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

/// Profiles of a temporary home whose catalog is a real Git repository, read by the real Git.
@Suite("Planning an update of a Claude Code plugin")
struct AIToolsClaudePlanningTests {
    // MARK: - The whole chain

    @Test func aCleanPluginOfAClonedCatalogIsAdmittedAndReadingItWritesNothing() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        let before = profile.fixture.fingerprint()

        let plan = try #require(try await profile.plan())
        let installed = try await profile.planning.installed(Profile.plugin)
        let admission = await profile.admission(of: plan)

        #expect(admission == .admitted)
        #expect(plan.changes == AIToolsContentChanges(
            changes: [AIToolsContentChange(part: .instruction, kind: .changed, name: "skills/format/SKILL.md")],
            isComplete: true
        ))
        #expect(plan.candidate == .version("1.1.0"))
        #expect(installed == plan.installed)
        #expect(installed == AIToolsInstalledFacts(version: "1.0.0", gitCommitSha: profile.revision))
        #expect(profile.fixture.fingerprint() == before)
    }

    @Test func anEditedPluginIsRefused() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        try profile.fixture.write("mine\n", to: "\(Profile.install)/skills/format/SKILL.md")

        let plan = try #require(try await profile.plan())

        #expect(await profile.admission(of: plan) == .refused(.localChanges))
    }

    // MARK: - The plan

    @Test func twoReadsOfAnUnchangedProfileGiveEqualPlansAndAChangedFileADifference() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }

        let first = try #require(try await profile.plan())
        #expect(first.differences(from: try await profile.plan()).isEmpty)

        try profile.fixture.write("#!/bin/sh\n", to: "\(Profile.catalog)/plugins/formatter/hooks/run.sh")
        #expect(first.differences(from: try await profile.plan()) == [.changes])
    }

    @Test func contentThatIsNotOnThisMacIsNotCompared() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        try profile.writeEntry(#""version": "1.1.0", "source": { "source": "url", "url": "https://example.com/a.git" }"#)

        #expect(try #require(try await profile.plan()).changes == .unverified)
    }

    @Test func contentTheCatalogEntryBringsItselfLeavesTheComparisonIncomplete() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        try profile.writeEntry(#""source": "./plugins/formatter", "hooks": { "Stop": [] }"#)

        let plan = try #require(try await profile.plan())

        #expect(!plan.changes.isComplete)
        #expect(!plan.changes.changes.isEmpty)
        #expect(await profile.admission(of: plan) == .needsConsent([.hooks]))
    }

    @Test func aDamagedCatalogIsAnErrorAndAnInstalledVersionThatIsOfferedGivesNoPlan() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }

        try profile.writeInstalls([profile.installEntry(version: "1.1.0")])
        #expect(try await profile.plan() == nil)

        try profile.fixture.write("{ ", to: "\(Profile.catalog)/.claude-plugin/marketplace.json")
        await #expect(throws: AIToolsCheckFailure.damagedData) { try await profile.plan() }
        #expect(try await profile.planning.installed(Profile.plugin)?.version == "1.1.0")

        try profile.fixture.write("{ ", to: Profile.list)
        await #expect(throws: AIToolsCheckFailure.damagedData) { try await profile.planning.installed(Profile.plugin) }
    }

    @Test func whatIsInstalledIsUnknownWithoutAnEntryOrWhenTheEntriesDisagree() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }

        try profile.writeInstalls([profile.installEntry(version: "1.0.0"), profile.installEntry(version: "1.1.0")])
        #expect(try await profile.planning.installed(Profile.plugin) == nil)
        try profile.writeInstalls([])
        #expect(try await profile.planning.installed(Profile.plugin) == nil)
    }

    // MARK: - Local changes

    private struct Edit {
        let name: String
        let expected: Bool?
        let make: (Profile) throws -> Void
    }

    @Test func onlyADifferenceThatShowsAnEditCountsAsOne() async throws {
        let skill = "\(Profile.install)/skills/format/SKILL.md"
        let cases = [
            Edit(name: "marks of Claude Code and Finder", expected: false) {
                try $0.fixture.write("", to: "\(Profile.install)/.in_use/1")
                try $0.fixture.write("", to: "\(Profile.install)/skills/.DS_Store")
            },
            Edit(name: "added file", expected: true) { try $0.fixture.write("x", to: "\(Profile.install)/skills/mine/SKILL.md") },
            Edit(name: "file left out", expected: nil) { try $0.fixture.remove(skill) },
            Edit(name: "bytecode of a script that ran", expected: nil) {
                try $0.fixture.write("x", to: "\(Profile.install)/__pycache__/a.pyc")
            },
            Edit(name: "other line endings", expected: nil) { try $0.fixture.write("old\r\n", to: skill) },
            Edit(name: "other mode", expected: nil) { try $0.fixture.setPermissions(0o755, at: skill) },
            Edit(name: "converted only by a rule the revision does not have", expected: true) {
                try $0.fixture.write("*.md filter=lfs\n", to: "\(Profile.catalog)/.gitattributes")
                try $0.fixture.write("large", to: skill)
            },
            Edit(name: "revision not on this Mac", expected: nil) {
                try $0.writeInstalls([$0.installEntry(revision: String(repeating: "a", count: 40))])
            },
            Edit(name: "no revision", expected: nil) { try $0.writeInstalls([$0.installEntry(revision: nil)]) },
            Edit(name: "plugin of its own repository", expected: nil) {
                try $0.writeEntry(#""source": { "source": "url", "url": "https://example.com/a.git" }"#)
            },
        ]
        for row in cases {
            let profile = try await Profile()
            defer { profile.tearDown() }
            try row.make(profile)
            #expect(await profile.facts().hasLocalChanges == row.expected, "\(row.name)")
        }
    }

    @Test func aFileTheInstalledRevisionConvertsIsNotTakenForAnEdit() async throws {
        let profile = try await Profile(attributes: "*.md filter=lfs\n")
        defer { profile.tearDown() }
        try profile.fixture.write("large", to: "\(Profile.install)/skills/format/SKILL.md")

        #expect(await profile.facts().hasLocalChanges == nil)
    }

    @Test func withoutGitAClonedCatalogProvesNothing() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }

        let facts = await AIToolsClaudePlanning(home: profile.fixture.home, git: { nil }).facts(for: Profile.plugin)

        #expect(facts.hasLocalChanges == nil)
    }

    @Test func aCopyWithoutGitProvesOnlyTheRevisionItIsStampedWith() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        let skill = "\(Profile.catalog)/plugins/formatter/skills/format/SKILL.md"
        try profile.fixture.remove("\(Profile.catalog)/.git")
        try profile.fixture.write(profile.revision, to: "\(Profile.catalog)/.gcs-sha")
        #expect(await profile.facts().hasLocalChanges == true)

        try profile.fixture.write("old\n", to: skill)
        try profile.fixture.write(#"{ "version": "1.0.0" }"#, to: "\(Profile.catalog)/plugins/formatter/.claude-plugin/plugin.json")
        #expect(await profile.facts().hasLocalChanges == false)

        try profile.fixture.write(String(repeating: "b", count: 40), to: "\(Profile.catalog)/.gcs-sha")
        #expect(await profile.facts().hasLocalChanges == nil)
    }

    @Test func gitIsAskedWithoutLocksHooksConfigurationOrNetwork() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        let runner = RecordingRunner()

        _ = await AIToolsClaudePlanning(home: profile.fixture.home, runner: runner, git: { Profile.git }).facts(for: Profile.plugin)

        let request = try #require(runner.requests.first)
        #expect(request.arguments.contains("--no-optional-locks"))
        #expect(request.arguments.suffix(4) == ["ls-tree", "-r", "-z", "\(profile.revision):plugins/formatter"])
        #expect(!request.inheritParentEnvironment)
        #expect(request.environment["GIT_NO_LAZY_FETCH"] == "1")
        #expect(request.environment["GIT_ALLOW_PROTOCOL"] == "")
        #expect(request.environment["GIT_CONFIG_GLOBAL"] == "/dev/null")
        #expect(request.outputLogging == .suppressed)
    }

    // MARK: - Source conflict

    private struct Sources {
        let listed: String
        let settings: String?
        let expected: Bool?

        init(_ listed: String, _ settings: String?, _ expected: Bool?) {
            self.listed = listed
            self.settings = settings
            self.expected = expected
        }
    }

    @Test func settingsAndTheCatalogListConflictOnlyWhenTheyPlainlyNameTwoSources() async throws {
        let git = #"{ "source": "git", "url": "https://git.example.com/a/tools.git" }"#
        let cases = [
            Sources(Profile.gitHub, nil, false),
            Sources(Profile.gitHub, "{}", false),
            Sources(Profile.gitHub, #"{ "extraKnownMarketplaces": { "other": { "source": 1 } } }"#, false),
            Sources(Profile.gitHub, Self.settings(Profile.gitHub), false),
            Sources(Profile.gitHub, Self.settings(#"{ "source": "git", "url": "git@github.com:Example/tools.git" }"#), false),
            Sources(Profile.gitHub, Self.settings(#"{ "source": "github", "repo": "someone/tools" }"#), true),
            Sources(Profile.gitHub, Self.settings(#"{ "source": "github", "repo": "example/tools", "ref": "beta" }"#), true),
            Sources(Profile.gitHub, Self.settings(#"{ "source": "directory", "path": "/srv/tools" }"#), true),
            Sources(Profile.gitHub, Self.settings(#"{ "source": "github", "repo": "example/tools", "new": 1 }"#), nil),
            Sources(Profile.gitHub, Self.settings(#"{ "source": "unknown" }"#), nil),
            Sources(Profile.gitHub, Self.settings("1"), nil),
            Sources(Profile.gitHub, #"{ "extraKnownMarketplaces": 1 }"#, nil),
            Sources(Profile.gitHub, "{ ", nil),
            Sources(git, Self.settings(git), false),
            Sources(git, Self.settings(#"{ "source": "git", "url": "https://git.example.com:8443/a/tools.git" }"#), nil),
            Sources("1", nil, nil),
        ]
        let profile = try await Profile()
        defer { profile.tearDown() }
        for row in cases {
            try profile.writeCatalogList(source: row.listed)
            if let settings = row.settings {
                try profile.fixture.write(settings, to: Profile.settings)
            } else {
                try? profile.fixture.remove(Profile.settings)
            }
            #expect(await profile.facts().hasSourceConflict == row.expected, "\(row.listed) \(row.settings ?? "no settings")")
        }
    }

    @Test func twoInstallEntriesThatDifferAreAConflictAndNoEntryIsUnknown() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }

        try profile.writeInstalls([profile.installEntry(), profile.installEntry()])
        #expect(await profile.facts().hasSourceConflict == false)
        try profile.writeInstalls([profile.installEntry(), profile.installEntry(revision: nil)])
        #expect(await profile.facts().hasSourceConflict == true)
        try profile.writeInstalls([])
        #expect(await profile.facts().hasSourceConflict == nil)
    }

    // MARK: - Demands

    @Test func demandsComeFromTheKindOfSourceAndFromSecretSettings() async throws {
        let inside = #""source": "./plugins/formatter""#
        let cases: [(entry: String, expected: Set<AIToolsVendorDemand>?)] = [
            (inside, []),
            (#""source": { "source": "github", "repo": "example/a" }"#, []),
            (#""source": { "source": "command", "command": "x" }"#, [.command]),
            (inside + #", "userConfig": { "token": { "sensitive": true } }"#, [.credentials]),
            (inside + #", "userConfig": { "theme": { "sensitive": false } }"#, []),
            (inside + #", "userConfig": 1"#, nil),
            (#""source": { "source": "something-new" }"#, nil),
            (#""source": "./plugins/missing""#, nil),
            (#""source": 1"#, nil),
        ]
        let profile = try await Profile()
        defer { profile.tearDown() }
        for row in cases {
            try profile.writeEntry(row.entry)
            #expect(await profile.facts().vendorDemands == row.expected, "\(row.entry)")
        }

        try profile.writeEntry(inside + #" }, { "name": "formatter", "source": { "source": "command" }"#)
        #expect(await profile.facts().vendorDemands == nil, "it is not known which of two entries counts")

        try profile.writeEntry(inside)
        try profile.fixture.write(
            #"{ "version": "1.1.0", "userConfig": { "token": { "sensitive": true } } }"#,
            to: "\(Profile.catalog)/plugins/formatter/.claude-plugin/plugin.json"
        )
        #expect(await profile.facts().vendorDemands == [.credentials])
    }

    // MARK: - Fixtures

    private static func settings(_ source: String) -> String {
        "{ \"extraKnownMarketplaces\": { \"tools\": { \"source\": \(source) } } }"
    }

    private final class RecordingRunner: ProcessRunning {
        private let recorded = Mutex<[ProcessRequest]>([])

        var requests: [ProcessRequest] { recorded.withLock { $0 } }

        func run(_ request: ProcessRequest) async throws -> ProcessResult {
            recorded.withLock { $0.append(request) }
            return ProcessResult(exitCode: 1, stdout: "", stderr: "")
        }

        func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
            AsyncThrowingStream { $0.finish() }
        }
    }

    /// `formatter` installed at 1.0.0 from the first commit of its catalog, whose second commit
    /// offers 1.1.0 with one changed skill. `attributes` are in the first commit only.
    struct Profile {
        static let git = URL(filePath: "/usr/bin/git")
        static let plugin = AIToolsPlanSamples.identity("formatter@tools")
        static let catalog = ".claude/plugins/marketplaces/tools"
        static let install = ".claude/plugins/cache/tools/formatter/1.0.0"
        static let list = ".claude/plugins/installed_plugins.json"
        static let settings = ".claude/settings.json"
        static let gitHub = #"{ "source": "github", "repo": "example/tools" }"#

        let fixture: ClaudeProfileFixture
        let revision: String

        init(attributes: String? = nil) async throws {
            fixture = try ClaudeProfileFixture("planning")
            let repository = fixture.home.appending(path: Self.catalog).path
            func commit() async throws -> String {
                try await Self.run(["add", "--all"], in: repository)
                try await Self.run(["commit", "--quiet", "--message", "fixture"], in: repository)
                return try await Self.run(["rev-parse", "HEAD"], in: repository).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            for folder in ["\(Self.catalog)/plugins/formatter", Self.install] {
                try Self.writePlugin(fixture, folder, version: "1.0.0", skill: "old\n")
            }
            try Self.writeEntry(fixture, #""source": "./plugins/formatter""#)
            try await Self.run(["init", "--quiet", "--initial-branch=fixture"], in: repository)
            let rules = "\(Self.catalog)/.gitattributes"
            if let attributes { try fixture.write(attributes, to: rules) }
            revision = try await commit()
            if attributes != nil { try fixture.remove(rules) }
            try Self.writePlugin(fixture, "\(Self.catalog)/plugins/formatter", version: "1.1.0", skill: "new\n")
            _ = try await commit()
            try writeCatalogList(source: Self.gitHub)
            try writeInstalls([installEntry()])
        }

        var planning: AIToolsClaudePlanning { AIToolsClaudePlanning(home: fixture.home, git: { Self.git }) }

        func tearDown() { fixture.tearDown() }

        func plan() async throws -> AIToolsOperationPlan? { try await planning.plan(for: Self.plugin) }

        func facts() async -> AIToolsAdmissionFacts { await planning.facts(for: Self.plugin) }

        func admission(of plan: AIToolsOperationPlan) async -> AIToolsAdmission {
            await AIToolsAdmissionRule(facts: planning.facts(for:)).admission(of: plan, consent: nil)
        }

        func installEntry(version: String = "1.0.0") -> String { installEntry(version: version, revision: revision) }

        func installEntry(version: String = "1.0.0", revision: String?) -> String {
            let path = fixture.home.appending(path: Self.install).path
            let recorded = revision.map { ", \"gitCommitSha\": \"\($0)\"" } ?? ""
            return "{ \"scope\": \"user\", \"version\": \"\(version)\", \"installPath\": \"\(path)\"\(recorded) }"
        }

        func writeInstalls(_ entries: [String]) throws {
            try fixture.write(
                "{ \"version\": 2, \"plugins\": { \"formatter@tools\": [\(entries.joined(separator: ", "))] } }", to: Self.list
            )
        }

        func writeCatalogList(source: String) throws {
            let folder = fixture.home.appending(path: Self.catalog).path
            try fixture.write(
                "{ \"tools\": { \"source\": \(source), \"installLocation\": \"\(folder)\" } }",
                to: ".claude/plugins/known_marketplaces.json"
            )
        }

        func writeEntry(_ members: String) throws { try Self.writeEntry(fixture, members) }

        private static func writeEntry(_ fixture: ClaudeProfileFixture, _ members: String) throws {
            try fixture.write(
                "{ \"plugins\": [{ \"name\": \"formatter\", \(members) }] }", to: "\(catalog)/.claude-plugin/marketplace.json"
            )
        }

        private static func writePlugin(_ fixture: ClaudeProfileFixture, _ folder: String, version: String, skill: String) throws {
            try fixture.write("{ \"version\": \"\(version)\" }", to: "\(folder)/.claude-plugin/plugin.json")
            try fixture.write(skill, to: "\(folder)/skills/format/SKILL.md")
        }

        @discardableResult
        static func run(_ arguments: [String], in repository: String) async throws -> String {
            let result = try await ProcessRunner().run(ProcessRequest(
                executableURL: git,
                arguments: ["-C", repository, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid"] + arguments,
                environment: ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"],
                timeouts: .init(deadline: 20, idle: 20)
            ))
            try #require(result.exitCode == 0)
            return result.stdout
        }
    }
}
