import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

/// A home, a source and a clone of it used as a skill, all in one temporary folder. Git runs for real,
/// without the configuration of this Mac and without the network.
struct SkillGitSandbox {
    static let git = URL(filePath: "/usr/bin/git")
    static let item = AIToolsItem.skill(name: "notes", agent: .claudeCode)

    /// Part of the source's address, and of nothing else.
    let marker = "private-\(UUID().uuidString)"
    let base: URL
    let runner = SkillGitRecordingRunner()

    var home: URL { base.appending(path: "home") }
    var temporary: URL { base.appending(path: "temporary") }
    var source: URL { base.appending(path: marker) }
    var skill: URL { home.appending(path: ".claude/skills/notes") }

    init(sourceFiles: [String: String] = ["SKILL.md": "one\n", "scripts/run.sh": "echo one\n"]) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "wega-skill-git-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let resolved = try #require(realpath(folder.path, nil))
        defer { free(resolved) }
        base = URL(filePath: String(cString: resolved), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: skill.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await git(["init", "--quiet", "--initial-branch=main", source.path], in: base)
        try await publish(sourceFiles)
        try await git(["clone", "--quiet", source.path, skill.path], in: base)
    }

    func provider(
        git: URL? = SkillGitSandbox.git, transports: Set<String> = ["file"]
    ) -> SkillGitChangeProvider {
        SkillGitChangeProvider(home: home, git: git, runner: runner, transports: transports, temporary: temporary)
    }

    func finding() async throws -> AIToolsChangeFinding {
        try await provider().finding(for: .update(Self.item))
    }

    func readyPlan() async throws -> AIToolsChangePlan {
        guard case .ready(let plan) = try await finding() else {
            throw Failure.notReady
        }
        return plan
    }

    /// Commits `files` to the source and gives the new commit.
    @discardableResult
    func publish(_ files: [String: String]) async throws -> String {
        try write(files, in: source)
        return try await commit(in: source)
    }

    @discardableResult
    func commit(in repository: URL) async throws -> String {
        try await git(["add", "--all", "--force"], in: repository)
        try await git(["commit", "--quiet", "--allow-empty", "--message", "change"], in: repository)
        return try await head(of: repository)
    }

    func head(of repository: URL) async throws -> String {
        try await git(["rev-parse", "HEAD"], in: repository)
    }

    func write(_ files: [String: String], in folder: URL) throws {
        for (path, text) in files {
            let file = folder.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
    }

    @discardableResult
    func git(_ arguments: [String], in folder: URL) async throws -> String {
        let result = try await ProcessRunner().run(ProcessRequest(
            executableURL: Self.git,
            arguments: ["-C", folder.path, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid"] + arguments,
            environment: [
                "HOME": home.path, "PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"
            ],
            inheritParentEnvironment: false,
            timeouts: .init(deadline: 30, idle: 30)
        ))
        guard result.exitCode == 0 else { throw Failure.git(result.stderr) }
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every file and link of the copy with its bytes, Git's own included.
    func contents() throws -> [String: Data] {
        var result: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: skill.path) {
            let full = skill.appending(path: path).path
            result[path] = FileManager.default.contents(atPath: full) ?? Data("folder".utf8)
        }
        return result
    }

    func leftovers() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: temporary.path)
    }

    func remove() {
        try? FileManager.default.removeItem(at: base)
    }

    enum Failure: Error {
        case notReady
        case git(String)
    }
}

/// Runs everything for real, but for the commands a test answers itself.
final class SkillGitRecordingRunner: ProcessRunning {
    private struct State {
        var requests: [ProcessRequest] = []
        var answers: [String: ProcessResult] = [:]
        var hooks: [String: @Sendable () async throws -> Void] = [:]
    }

    private let state = Mutex(State())

    var requests: [ProcessRequest] { state.withLock { $0.requests } }

    func answer(_ command: String, _ result: ProcessResult) {
        state.withLock { $0.answers[command] = result }
    }

    /// Runs `action` once, right before the next `command`.
    func before(_ command: String, _ action: @escaping @Sendable () async throws -> Void) {
        state.withLock { $0.hooks[command] = action }
    }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        let command = Self.command(of: request)
        let (answer, hook) = state.withLock { state in
            state.requests.append(request)
            return (state.answers[command], state.hooks.removeValue(forKey: command))
        }
        try await hook?()
        if let answer { return answer }
        return try await ProcessRunner().run(request)
    }

    func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    /// The first argument that is neither an option of Git itself nor the value of one.
    static func command(of request: ProcessRequest) -> String {
        var rest = request.arguments[...]
        while let first = rest.first, first.hasPrefix("-") {
            rest = rest.dropFirst(first == "-c" || first == "-C" ? 2 : 1)
        }
        return rest.first ?? ""
    }
}
