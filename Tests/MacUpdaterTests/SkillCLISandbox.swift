import Foundation
import Synchronization
import WegaTestSupport
@testable import MacUpdaterCore

/// A temporary home with the skill `demo` in the shared folder, its record, an installed Skills CLI
/// and a Node.js. The programs are empty files: the double answers for them.
final class SkillCLISandbox: ProcessRunning {
    enum Source: String, CaseIterable, Sendable {
        case github, git

        /// Computed outside the code under test, with `git mktree` and with the CLI's own algorithm.
        var old: String {
            self == .github ? "703e412ce11eaf2c6c2488b5732c6219f4137e78"
                : "ae11e9f896e01823ae9f8c609c8edfc31fd2b7bde4a703b22dec770b7d893bb8"
        }

        var new: String {
            self == .github ? "dff90db204e80ef5130a8a58a6275aaa6af286a3"
                : "3f6f91fc6177e5eab091455345201d083d05c4194b3a40aec82c0f25a1aa925a"
        }
    }

    static let item = AIToolsItem.skill(name: "demo", agent: nil)
    static let target = AIToolsChangeTarget.update(item)
    static let secret = "secret-client"
    static let entryPath = "tools/lib/node_modules/skills/bin/cli.mjs"

    let fixture: ClaudeProfileFixture
    let source: Source
    let stateFolder: String
    private let environment: [String: String]
    private let recorded = Mutex<[ProcessRequest]>([])
    private let nodeVersion = Mutex("v24.22.3\n")
    private let checkAnswer = Mutex<String?>(nil)
    private let update = Mutex<@Sendable (SkillCLISandbox) throws -> String>({ try $0.install() })

    init(_ source: Source = .github, stateFolder: String = ".agents", environment: [String: String] = [:]) throws {
        self.source = source
        self.stateFolder = stateFolder
        let fixture = try ClaudeProfileFixture("skills-cli")
        self.fixture = fixture
        self.environment = environment.mapValues { $0.replacing("HOME", with: fixture.home.path) }
        try writeSkill("demo", greeting: "Hello")
        try writeSkill("other", greeting: "Other")
        try writeLock(["demo": entry(), "other": entry(hash: String(repeating: "a", count: 40))])
        try fixture.write("", to: Self.entryPath)
        try fixture.setPermissions(0o755, at: Self.entryPath)
        try writePackage(version: "1.13.1")
        try fixture.link("tools/bin/skills", to: url(Self.entryPath))
        try fixture.write("", to: "tools/bin/node")
        try fixture.setPermissions(0o755, at: "tools/bin/node")
    }

    func tearDown() { fixture.tearDown() }

    func provider(hasGit: Bool = true) -> SkillCLIChangeProvider {
        SkillCLIChangeProvider(.init(
            runner: self, home: fixture.home, environment: environment,
            searchPath: { [bin = url("tools/bin").path] in ["relative", bin] }, knownFolders: [], hasGit: { hasGit }
        ))
    }

    func finding() async throws -> AIToolsChangeFinding {
        try await provider().finding(for: Self.target)
    }

    /// The plan of an update that is there; anything else fails the test.
    func plan() async throws -> AIToolsChangePlan {
        guard case .ready(let plan) = try await finding() else { throw CocoaError(.featureUnsupported) }
        return plan
    }

    // MARK: - files

    func url(_ path: String) -> URL { fixture.home.appending(path: path) }

    func writeSkill(_ name: String, below folder: String = ".agents/skills", greeting: String) throws {
        let root = "\(folder)/\(name)"
        try fixture.write("---\nname: demo\n---\n\(greeting)\n", to: "\(root)/SKILL.md")
        try fixture.write("#!/bin/sh\necho hi\n", to: "\(root)/scripts/run.sh")
        try fixture.setPermissions(0o755, at: "\(root)/scripts/run.sh")
        try fixture.write("x\n", to: "\(root)/scripts.txt")
    }

    func entry(hash: String? = nil, changing: [String: String?] = [:]) -> [String: String] {
        var fields = [
            "source": "\(Self.secret)/one", "sourceType": source.rawValue, "sourceUrl": "https://example.invalid/\(Self.secret)/one.git",
            "skillPath": "skills/demo/SKILL.md", "skillFolderHash": hash ?? source.old, "updatedAt": "2026-12-30T09:07:15.547Z",
        ]
        for (key, value) in changing { fields[key] = value }
        return fields
    }

    func writeLock(_ skills: [String: [String: String]], version: Int = 3) throws {
        let data = try JSONSerialization.data(withJSONObject: ["version": version, "skills": skills])
        try fixture.write(String(decoding: data, as: UTF8.self), to: "\(stateFolder)/.skill-lock.json")
    }

    func writePackage(version: String, name: String = "skills") throws {
        try fixture.write("{\"name\":\"\(name)\",\"version\":\"\(version)\"}", to: "tools/lib/node_modules/skills/package.json")
    }

    /// What the CLI does for `demo` when it succeeds, and its answer.
    @discardableResult
    func install() throws -> String {
        try writeSkill("demo", greeting: "Hello again")
        try writeLock(["demo": entry(hash: source.new), "other": entry(hash: String(repeating: "a", count: 40))])
        return Self.answer("updated", ["hash": source.new])
    }

    // MARK: - the command

    static func answer(_ status: String, _ more: [String: String] = [:], name: String = "demo", scope: String = "global") -> String {
        let fields = ["name": name, "scope": scope, "source": "\(secret)/one", "status": status].merging(more) { $1 }
        return "[{" + fields.map { "\"\($0.key)\":\"\($0.value)\"" }.joined(separator: ",") + "}]"
    }

    func setNode(_ version: String) { nodeVersion.withLock { $0 = version } }
    func setCheck(_ answer: String) { checkAnswer.withLock { $0 = answer } }
    func onUpdate(_ action: @escaping @Sendable (SkillCLISandbox) throws -> String) { update.withLock { $0 = action } }

    var requests: [ProcessRequest] { recorded.withLock { $0 } }
    /// What the CLI itself was asked, without the path of its file.
    var commands: [[String]] {
        requests.map(\.arguments).filter { $0.first == url(Self.entryPath).path }.map { Array($0.dropFirst()) }
    }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        recorded.withLock { $0.append(request) }
        if request.arguments == ["--version"] {
            return ProcessResult(exitCode: 0, stdout: nodeVersion.withLock { $0 }, stderr: "")
        }
        if request.arguments.contains("check") {
            let outdated = Self.answer("outdated", ["hash": source.old, "latestHash": source.new])
            // A check ends with 1 for an update as well as for a failure.
            return ProcessResult(exitCode: 1, stdout: checkAnswer.withLock { $0 } ?? outdated, stderr: "")
        }
        let answer = try update.withLock { $0 }(self)
        return ProcessResult(exitCode: answer.contains("\"failed\"") ? 1 : 0, stdout: answer, stderr: "")
    }

    func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}
