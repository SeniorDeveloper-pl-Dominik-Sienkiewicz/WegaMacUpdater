import CryptoKit
import Foundation
import Synchronization
@testable import MacUpdaterCore

/// A temporary home with one skill of the Skills CLI, its neighbour in the lock, and Wega's own folder.
final class AIToolsRecoveryBench: Sendable {
    static let day: TimeInterval = 24 * 60 * 60
    static let first = ["SKILL.md": "# First", "scripts/run.sh": "echo 1"]
    static let second = ["SKILL.md": "# Second", "new.md": "added"]

    let base: URL
    let item = AIToolsItem.skill(name: "notes", agent: nil)
    let journal: AIToolsOperationJournal
    private let clock = Mutex(AIToolsPlanSamples.checkedAt)
    private let free = Mutex<Int64?>(.max)

    init() throws {
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        guard let real = realpath(temporary, nil) else { throw CocoaError(.fileNoSuchFile) }
        defer { Darwin.free(real) }
        base = URL(filePath: String(cString: real)).appending(path: "wega-recovery-\(UUID().uuidString)")
        journal = AIToolsOperationJournal(fileURL: base.appending(path: "wega/journal.json"))
        try install(Self.first)
    }

    deinit {
        try? FileManager.default.removeItem(at: base)
    }

    var home: URL { base.appending(path: "home") }
    var skills: URL { home.appending(path: ".agents/skills") }
    var folder: URL { skills.appending(path: "notes") }
    var lock: URL { home.appending(path: ".agents/.skill-lock.json") }
    var root: URL { base.appending(path: "wega/copies") }
    var material: AIToolsRecoveryMaterial {
        AIToolsRecoveryMaterial(folder: folder.path, lockFile: lock.path, lockKey: "Notes")
    }

    var now: Date {
        get { clock.withLock { $0 } }
        set { clock.withLock { $0 = newValue } }
    }
    var freeBytes: Int64? {
        get { free.withLock { $0 } }
        set { free.withLock { $0 = newValue } }
    }

    func copies(_ limits: AIToolsRecoveryCopies.Limits = .standard) -> AIToolsRecoveryCopies {
        AIToolsRecoveryCopies(
            root: root, history: journal, limits: limits, freeBytes: { [self] _ in freeBytes }, now: { [self] in now }
        )
    }

    // MARK: - The skill

    func write(_ text: String, to path: String) throws {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// What the Skills CLI does: the folder is made anew and the entry gets the hash of the new content.
    func install(_ files: [String: String]) throws {
        try? FileManager.default.removeItem(at: folder)
        for (path, text) in files {
            try write(text, to: path)
            if path.hasSuffix(".sh") { try chmod(0o755, path) }
        }
        try Data(Self.lockText(hash: Self.hash(of: files)).utf8).write(to: lock)
    }

    func chmod(_ mode: Int, _ path: String) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.appending(path: path).path)
    }

    static func lockText(hash: String, neighbour: String = "1.50", version: Int = 3) -> String {
        """
        {
          "version": \(version),
          "skills": {
            "zeta \\"}{": { "source": "a/b", "weight": \(neighbour), "path": "x\\/y" },
            "Notes": {
              "sourceType": "github", "source": "sample/notes",
              "skillFolderHash": "\(hash)", "extra": [1, {"deep": null}]
            },
            "alpha": {"skills": {"Notes": {}}}
          },
          "unknown" : [ true , 2.0 ]
        }

        """
    }

    static func hash(of files: [String: String]) -> String {
        var hash = SHA256()
        for (path, text) in files.sorted(by: { $0.key < $1.key }) {
            hash.update(data: Data("\(path)\0\(text.utf8.count)\0\(text)".utf8))
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func state(_ files: [String: String]) -> AIToolsChangeState {
        AIToolsChangeState(revision: hash(of: files))
    }

    /// Every path under `url` with its mode and content, and the text of the lock.
    func installed() throws -> [String: String] {
        var found = try Self.contents(of: folder)
        found["lock"] = try String(contentsOf: lock, encoding: .utf8)
        return found
    }

    static func contents(of url: URL) throws -> [String: String] {
        var found: [String: String] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: url.path) {
            let place = url.appending(path: path).path
            let attributes = try FileManager.default.attributesOfItem(atPath: place)
            let mode = String((attributes[.posixPermissions] as? Int) ?? 0, radix: 8)
            switch attributes[.type] as? FileAttributeType {
            case .typeDirectory: found[path] = "folder \(mode)"
            case .typeSymbolicLink: found[path] = "link " + (try FileManager.default.destinationOfSymbolicLink(atPath: place))
            default: found[path] = "\(mode) " + (try String(contentsOfFile: place, encoding: .utf8))
            }
        }
        return found
    }

    func names(in url: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
    }

    // MARK: - Operations

    func start(_ item: AIToolsItem? = nil, undoing: UUID? = nil) async throws -> UUID {
        let item = item ?? self.item
        let (before, after) = undoing == nil ? (Self.first, Self.second) : (Self.second, Self.first)
        return try await journal.start(AIToolsChangePlan(
            target: undoing.map { .undo($0) } ?? .update(item), item: item, method: .skillsCLI,
            installed: Self.state(before), candidate: Self.state(after), recovery: undoing == nil ? material : nil
        ), at: now)
    }

    /// A whole update of the skill from the first content to the second.
    func update(_ copies: AIToolsRecoveryCopies) async throws -> UUID {
        let operation = try await start()
        try await copies.makeCopy(of: material, for: operation)
        try await journal.advance(operation, to: .running)
        try install(Self.second)
        await copies.rememberResult(of: material, for: operation, verified: Self.state(Self.second))
        try await journal.finish(operation, as: .updated, at: now)
        return operation
    }

    /// An update that got as far as its command, which then left what `leave` puts there.
    func startedUpdate(_ copies: AIToolsRecoveryCopies, leave: () throws -> Void) async throws -> UUID {
        let operation = try await start()
        try await copies.makeCopy(of: material, for: operation)
        try await journal.advance(operation, to: .running)
        try leave()
        return operation
    }

    /// The same, ended with an outcome that does not say what is there.
    func unprovedUpdate(
        _ copies: AIToolsRecoveryCopies, as outcome: AIToolsOperationOutcome = .unconfirmed, leave: () throws -> Void
    ) async throws -> UUID {
        let operation = try await startedUpdate(copies, leave: leave)
        await copies.rememberResult(of: material, for: operation, verified: nil)
        try await journal.finish(operation, as: outcome, at: now)
        return operation
    }

    /// The journal as the next launch opens it.
    func reopenedJournal() -> AIToolsOperationJournal {
        AIToolsOperationJournal(fileURL: base.appending(path: "wega/journal.json"))
    }

    /// Settles what is open as the next launch does; gives the outcomes, oldest first.
    func settleAfterRestart(_ copies: AIToolsRecoveryCopies) async throws -> [AIToolsOperationRecord] {
        let journal = reopenedJournal()
        let reader = AIToolsRestoreProvider(copies: copies, history: journal, home: home)
        try await AIToolsInterruptedChanges(journal: journal, provider: { _ in reader }, restore: reader, now: { [self] in now }).settle()
        return try await journal.operations()
    }

    /// The names an undo of `operation` uses beside the skill and beside the lock.
    func staging(_ operation: UUID) -> URL { skills.appending(path: ".wega-restore-\(operation.uuidString)") }
    func readyLock(_ operation: UUID) -> URL {
        home.appending(path: ".agents/.wega-restore-\(operation.uuidString).json")
    }

    /// A copy whose operation has ended.
    func finishedCopy(_ copies: AIToolsRecoveryCopies) async throws -> UUID {
        let operation = try await start()
        try await copies.makeCopy(of: material, for: operation)
        try await journal.finish(operation, as: .updated, at: now)
        return operation
    }
}
