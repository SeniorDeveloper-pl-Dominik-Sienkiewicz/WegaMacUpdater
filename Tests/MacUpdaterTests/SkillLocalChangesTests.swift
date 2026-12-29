import Testing
import Foundation
import Synchronization
@testable import MacUpdaterCore

@Suite("Local changes in a skill")
struct SkillLocalChangesTests {
    /// Computed outside the code under test, for the files `Fixture` writes, with git's object
    /// format and with the Skills CLI's content hash.
    private static let treeHash = "703e412ce11eaf2c6c2488b5732c6219f4137e78"
    private static let linkTreeHash = "b161b3661f4de40b1ffc6887dbda5f3ff854fffd"
    private static let contentHash = "ae11e9f896e01823ae9f8c609c8edfc31fd2b7bde4a703b22dec770b7d893bb8"
    private static let skillFileHash = "9b34eeb1b405043c26d452f75b4156e1518058680882fcb5c4d1ca44606e4a9f"

    private static let listing = [
        "100644 blob 4864772ae8cae78c12e3c398f322c5e4f9fc91ea\tSKILL.md",
        "100755 blob 4163036efa65bd4a469e752267498f01ea36a55c\tscripts/run.sh",
        "100644 blob 587be6b4c3f93f93c489c0111bba5596147a26cb\tscripts.txt"
    ].map { $0 + "\0" }.joined()

    // MARK: - Skills CLI records

    @Test(arguments: [treeHash, contentHash])
    func contentThatMatchesTheRecordIsUnchanged(record: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let state = await fixture.state(.skillsCLI(source: nil, folderHash: record))

        #expect(state == .unchanged)
        #expect(state.allowsWrite)
    }

    @Test(arguments: [treeHash, contentHash])
    func changeOnlyInAHelperScriptBlocksAWrite(record: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("scripts/run.sh", "#!/bin/sh\necho changed\n")

        let state = await fixture.state(.skillsCLI(source: nil, folderHash: record))

        #expect(state == .noBasis(.differsFromRecord))
        #expect(!state.allowsWrite)
    }

    @Test func recordedLinkCountsAsItsTarget() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.link("link.md", to: "SKILL.md")

        #expect(await fixture.state(.skillsCLI(source: nil, folderHash: Self.linkTreeHash)) == .unchanged)
        #expect(await fixture.state(.skillsCLI(source: nil, folderHash: Self.contentHash))
            == .noBasis(.unsupportedContent))
    }

    @Test(arguments: [treeHash, contentHash])
    func finderMetadataIsNotAChange(record: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("scripts/.DS_Store", "finder")

        #expect(await fixture.state(.skillsCLI(source: nil, folderHash: record)) == .unchanged)
    }

    @Test(arguments: ["metadata.json", "__pycache__/a.pyc"])
    func fileTheContentHashSkipsGivesNoBasis(path: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write(path, "{}")

        #expect(await fixture.state(.skillsCLI(source: nil, folderHash: Self.contentHash))
            == .noBasis(.uncoveredFiles))
    }

    @Test func recordOfTheSkillFileAloneDoesNotVouchForOtherFiles() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(await fixture.state(.skillsCLI(source: nil, folderHash: Self.skillFileHash))
            == .noBasis(.uncoveredFiles))
    }

    @Test(arguments: [
        (nil, AIToolsSkillNoBasis.noRecord),
        ("", .noRecord),
        ("abc123", .unsupportedRecord),
        (String(repeating: "z", count: 40), .unsupportedRecord)
    ] as [(String?, AIToolsSkillNoBasis)])
    func missingOrUnknownRecordGivesNoBasis(record: String?, reason: AIToolsSkillNoBasis) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(await fixture.state(.skillsCLI(source: nil, folderHash: record)) == .noBasis(reason))
    }

    @Test(arguments: [
        (AIToolsSkillOrigin.copiedFolder, AIToolsSkillNoBasis.noRecord),
        (.plugin(AIToolsPlanSamples.identity()), .managedByPlugin),
        (nil, .originUnknown)
    ] as [(AIToolsSkillOrigin?, AIToolsSkillNoBasis)])
    func originWithoutAnInstalledStateGivesNoBasis(
        origin: AIToolsSkillOrigin?, reason: AIToolsSkillNoBasis
    ) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(await fixture.state(origin) == .noBasis(reason))
    }

    @Test func missingFolderGivesNoBasis() async throws {
        let fixture = try Fixture()
        fixture.remove()

        #expect(await fixture.state(.skillsCLI(source: nil, folderHash: Self.treeHash)) == .noBasis(.unreadable))
    }

    // MARK: - The user's own Git copy

    @Test func committedContentIsUnchanged() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(await fixture.gitState(Self.answering(Self.listing)) == .unchanged)
    }

    @Test func addedRemovedAndChangedFilesAreNamed() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("scripts/run.sh", "#!/bin/sh\necho changed\n")
        try fixture.write("notes/new.txt", "new")
        try FileManager.default.removeItem(at: fixture.url("scripts.txt"))

        let state = await fixture.gitState(Self.answering(Self.listing))

        #expect(state == .changed([
            .init(path: "notes/new.txt", kind: .added),
            .init(path: "scripts.txt", kind: .removed),
            .init(path: "scripts/run.sh", kind: .changed)
        ]))
        #expect(!state.allowsWrite)
    }

    @Test func changeOfTheExecutableBitAloneIsAChange() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fixture.url("scripts/run.sh").path)

        #expect(await fixture.gitState(Self.answering(Self.listing))
            == .changed([.init(path: "scripts/run.sh", kind: .changed)]))
    }

    @Test func differenceThatLineEndingsExplainIsNotCalledAChange() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("scripts.txt", "x\r\n")

        #expect(await fixture.gitState(Self.answering(Self.listing)) == .noBasis(.converted))
    }

    @Test func differenceInAFileGitConvertsIsNotCalledAChange() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("scripts.txt", "large file content")
        let runner = Self.answering(Self.listing, filter: "lfs")

        #expect(await fixture.gitState(runner) == .noBasis(.converted))
    }

    @Test(arguments: [
        ("", 0, AIToolsSkillNoBasis.notCommitted),
        ("", 128, .gitFailed),
        ("160000 commit 4864772ae8cae78c12e3c398f322c5e4f9fc91ea\tsub\0", 0, .unsupportedContent),
        ("not a listing\0", 0, .gitFailed)
    ])
    func listingThatCannotBeComparedGivesNoBasis(
        listing: String, exitCode: Int, reason: AIToolsSkillNoBasis
    ) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(await fixture.gitState(Self.answering(listing, exitCode: Int32(exitCode))) == .noBasis(reason))
    }

    @Test func withoutGitThereIsNoBasis() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let comparison = AIToolsSkillLocalChanges(runner: Self.answering(Self.listing), git: nil)

        #expect(await comparison.state(of: fixture.skill(.gitCopy(repository: fixture.folder.path)))
            == .noBasis(.noGit))
    }

    @Test func gitReadsTheCommitWithoutHooksMonitorLocksOrNetwork() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let runner = Self.answering(Self.listing)

        _ = await fixture.gitState(runner)

        let request = try #require(runner.requests.first)
        #expect(runner.requests.count == 1)
        #expect(request.arguments == [
            "--no-optional-locks", "--no-pager",
            "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null",
            "-C", fixture.folder.path,
            "ls-tree", "-r", "-z", "HEAD:"
        ])
        #expect(!request.inheritParentEnvironment)
        #expect(request.environment["GIT_OPTIONAL_LOCKS"] == "0")
        #expect(request.environment["GIT_NO_LAZY_FETCH"] == "1")
        #expect(request.environment["GIT_ALLOW_PROTOCOL"] == "")
        #expect(request.environment["GIT_CONFIG_GLOBAL"] == "/dev/null")
        #expect(request.environment["GIT_CONFIG_NOSYSTEM"] == "1")
        #expect(request.environment["HOME"] == nil)
        #expect(request.timeout != nil && request.idleTimeout != nil)
        #expect(request.outputLogging == .suppressed)
        #expect(request.standardInput == .nullDevice)
    }

    /// A real repository whose own configuration names programs for Git to run.
    @Test func realRepositoryRunsNoneOfItsProgramsAndKeepsEveryByte() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let git = URL(filePath: "/usr/bin/git")
        let marker = fixture.url("../ran-\(UUID().uuidString)").standardizedFileURL
        defer { try? FileManager.default.removeItem(at: marker) }
        let setUp = { (arguments: [String]) in
            let result = try await ProcessRunner().run(ProcessRequest(
                executableURL: git,
                arguments: ["-C", fixture.folder.path, "-c", "user.name=Fixture",
                            "-c", "user.email=fixture@example.invalid"] + arguments,
                environment: ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"],
                timeouts: .init(deadline: 20, idle: 20)
            ))
            try #require(result.exitCode == 0)
        }
        try await setUp(["init", "--quiet", "--initial-branch=fixture"])
        try await setUp(["add", "--all"])
        try await setUp(["commit", "--quiet", "--message", "fixture"])
        try fixture.write("program.sh", "#!/bin/sh\ntouch '\(marker.path)'\ncat\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.url("program.sh").path)
        let program = fixture.url("program.sh").path
        try await setUp(["config", "core.fsmonitor", program])
        try await setUp(["config", "filter.trap.clean", program])
        try await setUp(["config", "filter.trap.process", program])
        try fixture.write(".gitattributes", "*.txt filter=trap\n")
        try fixture.write("scripts/run.sh", "#!/bin/sh\necho changed\n")
        try fixture.write("scripts.txt", "other\n")
        let before = try fixture.bytes()
        let comparison = AIToolsSkillLocalChanges(runner: ProcessRunner(), git: git)
        let skill = fixture.skill(.gitCopy(repository: fixture.folder.path))

        let state = await comparison.state(of: skill)

        #expect(state == .noBasis(.converted))
        #expect(!FileManager.default.fileExists(atPath: marker.path))
        #expect(try fixture.bytes() == before)

        try FileManager.default.removeItem(at: fixture.url(".gitattributes"))
        let unfiltered = await comparison.state(of: skill)

        #expect(unfiltered == .changed([
            .init(path: "program.sh", kind: .added),
            .init(path: "scripts.txt", kind: .changed),
            .init(path: "scripts/run.sh", kind: .changed)
        ]))
    }

    @Test func skillInsideAWorkingCopyIsReadFromItsOwnTree() async throws {
        let fixture = try Fixture(subfolder: "skills/demo")
        defer { fixture.remove() }
        let runner = Self.answering(Self.listing)

        #expect(await fixture.gitState(runner) == .unchanged)
        #expect(runner.requests.first?.arguments.last == "HEAD:skills/demo")
    }

    private static func answering(_ listing: String, filter: String = "unspecified", exitCode: Int32 = 0) -> Runner {
        Runner(listing: listing, filter: filter, exitCode: exitCode)
    }

    private final class Runner: ProcessRunning {
        private let listing: String
        private let filter: String
        private let exitCode: Int32
        private let recorded = Mutex<[ProcessRequest]>([])

        init(listing: String, filter: String, exitCode: Int32) {
            self.listing = listing
            self.filter = filter
            self.exitCode = exitCode
        }

        var requests: [ProcessRequest] { recorded.withLock { $0 } }

        func run(_ request: ProcessRequest) async throws -> ProcessResult {
            recorded.withLock { $0.append(request) }
            let output = request.arguments.contains("check-attr") ? attributes(for: request.arguments) : listing
            return ProcessResult(exitCode: exitCode, stdout: output, stderr: "")
        }

        /// As `git check-attr -z` prints it: a path, an attribute and its value, for every pair.
        private func attributes(for arguments: [String]) -> String {
            let paths = arguments.drop { $0 != "--" }.dropFirst()
            let fields = paths.flatMap { path in
                [path, "filter", filter, path, "ident", "unspecified", path, "working-tree-encoding", "unspecified"]
            }
            return fields.map { $0 + "\0" }.joined()
        }

        func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
            AsyncThrowingStream { $0.finish() }
        }
    }

    private struct Fixture {
        private let base: URL
        private let repository: URL
        let folder: URL

        init(subfolder: String = "") throws {
            let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            base = URL(filePath: realpathString(temporary.path), directoryHint: .isDirectory)
                .appending(path: "wega-skill-\(UUID().uuidString)")
            repository = base.appending(path: "copy")
            folder = subfolder.isEmpty ? repository : repository.appending(path: subfolder)
            try write("SKILL.md", "---\nname: demo\n---\nHello\n")
            try write("scripts/run.sh", "#!/bin/sh\necho hi\n")
            try write("scripts.txt", "x\n")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url("scripts/run.sh").path)
        }

        func url(_ path: String) -> URL { folder.appending(path: path) }

        func write(_ path: String, _ text: String) throws {
            let file = url(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) {
                let handle = try FileHandle(forWritingTo: file)
                defer { try? handle.close() }
                try handle.truncate(atOffset: 0)
                try handle.write(contentsOf: Data(text.utf8))
            } else {
                try Data(text.utf8).write(to: file)
            }
        }

        func link(_ path: String, to destination: String) throws {
            try FileManager.default.createSymbolicLink(atPath: url(path).path, withDestinationPath: destination)
        }

        func skill(_ origin: AIToolsSkillOrigin?) -> AIToolsSkill {
            AIToolsSkill(name: "demo", agent: nil, origin: origin, folder: folder.path, isLink: false)
        }

        func state(_ origin: AIToolsSkillOrigin?) async -> AIToolsSkillLocalState {
            await AIToolsSkillLocalChanges(git: nil).state(of: skill(origin))
        }

        func gitState(_ runner: Runner) async -> AIToolsSkillLocalState {
            await AIToolsSkillLocalChanges(runner: runner, git: URL(filePath: "/usr/bin/git"))
                .state(of: skill(.gitCopy(repository: repository.path)))
        }

        /// Every file of the working copy, Git's own included.
        func bytes() throws -> [String: Data] {
            var result: [String: Data] = [:]
            for path in try FileManager.default.subpathsOfDirectory(atPath: repository.path) {
                result[path] = FileManager.default.contents(atPath: repository.appending(path: path).path)
            }
            return result
        }

        func remove() {
            try? FileManager.default.removeItem(at: base)
        }
    }
}

private func realpathString(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
}
