import Foundation
import Synchronization
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

/// A refresh replaces the catalog's clone with one that no longer has the installed revision.
extension AIToolsClaudePlanningTests {
    private struct Edit {
        let name: String
        let isEarly: Bool
        let expected: Bool?
        let make: (Profile) throws -> Void
    }

    private static let skill = "\(Profile.install)/skills/format/SKILL.md"

    @Test func aCleanPluginIsAdmittedAfterRefreshesThatTookItsRevisionAway() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }

        await profile.refresh()
        #expect(await profile.facts().hasLocalChanges == nil, "without the saved originals nothing can be told")
        #expect(await profile.factsWithSaved().hasLocalChanges == false)

        await profile.refresh()
        let plan = try #require(try await profile.plan())
        let admission = await AIToolsAdmissionRule(facts: profile.refreshing().facts(for:)).admission(of: plan, consent: nil)
        #expect(admission == .admitted)
    }

    @Test func savedOriginalsShowAnEditMadeBeforeOrAfterTheRefresh() async throws {
        let edits = [
            Edit(name: "before", isEarly: true, expected: true) { try $0.fixture.write("mine\n", to: Self.skill) },
            Edit(name: "after", isEarly: false, expected: true) { try $0.fixture.write("mine\n", to: Self.skill) },
            Edit(name: "added file", isEarly: false, expected: true) {
                try $0.fixture.write("x", to: "\(Profile.install)/skills/mine/SKILL.md")
            },
            Edit(name: "file left out", isEarly: false, expected: nil) { try $0.fixture.remove(Self.skill) },
            Edit(name: "other mode", isEarly: false, expected: nil) { try $0.fixture.setPermissions(0o755, at: Self.skill) },
        ]
        for edit in edits {
            let profile = try await Profile()
            defer { profile.tearDown() }
            if edit.isEarly { try edit.make(profile) }
            await profile.refresh()
            if !edit.isEarly { try edit.make(profile) }

            #expect(await profile.factsWithSaved().hasLocalChanges == edit.expected, "\(edit.name)")
        }
    }

    @Test func aFileGitConvertedBeforeTheRefreshIsNotTakenForAnEdit() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        try profile.fixture.write("*.md filter=lfs\n", to: "\(Profile.catalog)/.gitattributes")
        try profile.fixture.write("large", to: Self.skill)
        await profile.refresh()
        try profile.fixture.remove("\(Profile.catalog)/.gitattributes")

        #expect(await profile.factsWithSaved().hasLocalChanges == nil)
    }

    @Test func nothingIsSavedWhenTheRevisionIsAlreadyGone() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        try await profile.replaceClone()

        await profile.refresh()

        #expect(!FileManager.default.fileExists(atPath: profile.savedFile.path))
        #expect(await profile.factsWithSaved().hasLocalChanges == nil)
    }

    @Test func aRecordServesOnlyTheInstallItWasMadeForAndIsDroppedAfterwards() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        await profile.refresh()
        let original = try Data(contentsOf: profile.savedFile)

        try profile.writeCatalogList(source: #"{ "source": "github", "repo": "someone/tools" }"#)
        #expect(await profile.factsWithSaved().hasLocalChanges == nil, "another source")
        try profile.writeCatalogList(source: Profile.gitHub)
        try profile.writeInstalls([profile.installEntry(), profile.installEntry(version: "0.9.0")])
        #expect(await profile.factsWithSaved().hasLocalChanges == nil, "installs that differ")
        try profile.writeInstalls([profile.installEntry()])
        #expect(await profile.factsWithSaved().hasLocalChanges == false)

        try profile.writeInstalls([profile.installEntry(revision: String(repeating: "a", count: 40))])
        #expect(await profile.factsWithSaved().hasLocalChanges == nil, "another revision")
        await profile.refresh()
        #expect(profile.saved.records().isEmpty)
        #expect(try Data(contentsOf: profile.savedFile) != original)
    }

    @Test func aDamagedPartialOrForeignFileProvesNothing() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        await profile.refresh()
        let whole = try String(contentsOf: profile.savedFile, encoding: .utf8)
        let envelope = try #require(try JSONSerialization.jsonObject(with: Data(whole.utf8)) as? [String: Any])
        var record = try #require((envelope["records"] as? [[String: Any]])?.first)
        var files = try #require(record["files"] as? [String: Any])
        try #require(files.removeValue(forKey: "skills/format/SKILL.md") != nil)
        record["files"] = files
        let partial = try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "records": [record]])

        for text in [
            String(whole.dropLast(20)), String(decoding: partial, as: UTF8.self),
            whole.replacingOccurrences(of: "\"schemaVersion\":1", with: "\"schemaVersion\":2"), "",
        ] {
            try #require(text != whole)
            try Data(text.utf8).write(to: profile.savedFile)
            #expect(await profile.factsWithSaved().hasLocalChanges == nil)
        }
        try Data(whole.utf8).write(to: profile.savedFile)
        #expect(await profile.factsWithSaved().hasLocalChanges == false)
    }

    @Test func aCloneGitCannotReadIsNotTakenForOneWithoutTheRevision() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        await profile.refresh()

        try profile.fixture.write("damaged", to: "\(Profile.catalog)/.git/HEAD")

        #expect(await profile.factsWithSaved().hasLocalChanges == nil)
    }

    @Test func theFileIsForItsOwnerOnlyAndHoldsNoAddressAndNoPathOfThisMac() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        try profile.writeCatalogList(source: #"{ "source": "git", "url": "https://me:secret@git.example.com/a/tools.git" }"#)

        await profile.refresh()

        let text = try String(contentsOf: profile.savedFile, encoding: .utf8)
        #expect(text.contains(profile.revision))
        #expect(!["secret", "example.com", "/Users", "/private", "marketplaces", "cache"].contains { text.contains($0) })
        let attributes = try FileManager.default.attributesOfItem(atPath: profile.savedFile.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
    }

    @Test func aSourceIsToldFromAnotherWithoutItsPassword() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        func fingerprint(_ source: String) throws -> String? {
            try profile.writeCatalogList(source: source)
            return profile.planning.sourceFingerprint(ofCatalog: "tools")
        }
        func git(_ url: String, _ more: String = "") -> String { "{ \"source\": \"git\", \"url\": \"\(url)\"\(more) }" }

        let plain = try #require(try fingerprint(git("https://git.example.com/a/tools.git")))
        #expect(try fingerprint(git("https://me:secret@git.example.com/a/tools.git")) == plain)
        for other in [
            git("https://git.example.com:8443/a/tools.git"), git("http://git.example.com/a/tools.git"),
            git("https://git.example.com/b/tools.git"), git("https://git.example.com/a/tools.git", #", "ref": "beta""#),
        ] {
            let found = try #require(try fingerprint(other))
            #expect(found != plain, "\(other)")
        }
        for unclear in [git("https://git.example.com/a/tools.git?token=x"), git("https://git.example.com/a", #", "new": "x""#), "1"] {
            #expect(try fingerprint(unclear) == nil, "\(unclear)")
        }
    }

    @Test func noTimeACancellationOrAFailedSaveLeavesThingsUnknownAndEnds() async throws {
        let profile = try await Profile()
        defer { profile.tearDown() }
        let runner = CountingRunner()
        await profile.refreshing(runner: runner).saveOriginals(beforeRefreshOf: "tools", within: .zero)
        #expect(runner.count == 0)

        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await profile.refreshing().saveOriginals(beforeRefreshOf: "tools")
        }.value
        #expect(!FileManager.default.fileExists(atPath: profile.savedFile.path))

        let refusing = AIToolsClaudePlanning(
            home: profile.fixture.home, git: { Profile.git }, savedOriginals: AIToolsSavedOriginals(storage: RefusingStorage())
        )
        await refusing.saveOriginals(beforeRefreshOf: "tools")
        try await profile.replaceClone()
        #expect(await refusing.facts(for: Profile.plugin).hasLocalChanges == nil)
    }

    @Test func recordsThatDoNotFitAreLeftOutWhole() throws {
        let fixture = try ClaudeProfileFixture("saved-originals")
        defer { fixture.tearDown() }
        let saved = AIToolsSavedOriginals(storage: FileUpdateJournalStorage(fileURL: fixture.home.appending(path: "saved.json")))
        let half = AIToolsSavedOriginals.fileCountLimit / 2 + 1
        let file = AIToolsSavedOriginals.File(mode: "100644", hash: String(repeating: "a", count: 40), isConverted: false)
        let records = try ["first@tools", "second@tools"].map { name in
            try AIToolsSavedOriginals.Record(
                key: .init(plugin: AIToolsPlanSamples.identity(name), revision: String(repeating: "b", count: 40), source: "c"),
                files: Dictionary(uniqueKeysWithValues: (0..<half).map { ("\($0)", file) })
            )
        }

        try saved.save(records)

        #expect(saved.records().map(\.key) == [records[0].key])
        #expect(saved.records().first?.files.count == half)
    }

    private final class CountingRunner: ProcessRunning {
        private let calls = Mutex(0)

        var count: Int { calls.withLock { $0 } }

        func run(_ request: ProcessRequest) async throws -> ProcessResult {
            calls.withLock { $0 += 1 }
            return ProcessResult(exitCode: 1, stdout: "", stderr: "")
        }

        func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
            AsyncThrowingStream { $0.finish() }
        }
    }

    private struct RefusingStorage: UpdateJournalStorage {
        func read() -> Data? { nil }
        func write(_ data: Data) throws { throw CocoaError(.fileWriteNoPermission) }
    }
}

private extension AIToolsClaudePlanningTests.Profile {
    var savedFile: URL { fixture.home.appending(path: "Wega/originals.json") }

    var saved: AIToolsSavedOriginals { AIToolsSavedOriginals(storage: FileUpdateJournalStorage(fileURL: savedFile)) }

    func refreshing(runner: any ProcessRunning = ProcessRunner()) -> AIToolsClaudePlanning {
        AIToolsClaudePlanning(home: fixture.home, runner: runner, git: { Self.git }, savedOriginals: saved)
    }

    func factsWithSaved() async -> AIToolsAdmissionFacts { await refreshing().facts(for: Self.plugin) }

    func refresh() async {
        await refreshing().saveOriginals(beforeRefreshOf: "tools")
        do { try await replaceClone() } catch { Issue.record(error) }
    }

    /// What Claude Code does: a new clone of the newest revision alone, in the place of the old one.
    func replaceClone() async throws {
        let repository = fixture.home.appending(path: Self.catalog).path
        try fixture.remove("\(Self.catalog)/.git")
        try await Self.run(["init", "--quiet", "--initial-branch=fixture"], in: repository)
        try await Self.run(["add", "--all"], in: repository)
        try await Self.run(["commit", "--quiet", "--message", "newest"], in: repository)
    }
}
