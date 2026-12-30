import CryptoKit
import Foundation

/// A clone Wega may update: it holds one skill and nothing else, follows a branch of a source, has no
/// change of the user's, and would run no program on the way. Everything here is only read.
struct SkillGitWorkingCopy: Equatable, Sendable {
    /// The absolute path of the clone, which is the skill's own folder.
    let repository: String
    let branch: String
    let source: SkillGitConfiguration.Source
    let head: String

    /// Tells one clone, branch and source from another without naming any of them.
    var fingerprint: String {
        let parts = [repository, branch, source.remote, source.branch, source.address]
        return AIToolsSkillLocalChanges.hex(SHA256.hash(data: Data(parts.joined(separator: "\0").utf8)))
    }

    private static let sharing = ["commondir", "objects/info/alternates", "config.worktree"]
    private static let unfinished = [
        "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "BISECT_LOG", "sequencer", "rebase-merge", "rebase-apply"
    ]
    private static let hooks: Set<String> = [
        "post-checkout", "post-merge", "pre-merge-commit", "post-rewrite", "reference-transaction", "post-index-change",
        "pre-auto-gc", "fsmonitor-watchman"
    ]

    /// Throws the `AIToolsChangeBlock` that keeps Wega from updating the clone.
    static func read(_ repository: String, transports: Set<String>, _ command: SkillGitCommand) async throws -> Self {
        let data = repository + "/.git"
        try requireOwnRepository(repository, data: data)
        let configuration = try await SkillGitConfiguration.read(repository, command)
        try configuration.requireOnlyHarmless()
        try requireNoHooks(data)

        let reference = try await command.run(["symbolic-ref", "--quiet", "HEAD"], in: repository)
        let name = reference.stdout.trimmingCharacters(in: .newlines)
        guard reference.exitCode == 0, name.hasPrefix("refs/heads/") else { throw AIToolsChangeBlock.noTrackedBranch }
        let branch = String(name.dropFirst("refs/heads/".count))
        let source = try configuration.source(of: branch, transports: transports)
        let head = try await command.answer(["rev-parse", "--verify", "--quiet", "HEAD^{commit}"], in: repository)
            .trimmingCharacters(in: .newlines)

        try await SkillGitCommitContent.read(head, in: repository, command).requireOnlyThisSkill()
        try await requireClean(repository, data: data, command)
        return Self(repository: repository, branch: branch, source: source, head: head)
    }

    // MARK: - Private

    private static func requireOwnRepository(_ repository: String, data: String) throws {
        // A file in the place of the folder is what a linked worktree and a submodule have.
        guard try kind(of: data) == S_IFDIR else { throw AIToolsChangeBlock.repositoryShared }
        let isShared = try sharing.contains { try kind(of: data + "/" + $0) != nil }
            || ["worktrees", "modules"].contains { try !names(in: data + "/" + $0).isEmpty }
        guard !isShared else { throw AIToolsChangeBlock.repositoryShared }
        var folder = URL(filePath: repository, directoryHint: .notDirectory)
        while folder.path != "/" {
            folder.deleteLastPathComponent()
            guard try kind(of: folder.appending(path: ".git").path) == nil else {
                throw AIToolsChangeBlock.repositoryShared
            }
        }
    }

    private static func requireNoHooks(_ data: String) throws {
        guard try hooks.isDisjoint(with: names(in: data + "/hooks")) else { throw AIToolsChangeBlock.repositoryHooks }
        let attributes = data + "/info/attributes"
        guard try kind(of: attributes) != nil else { return }
        guard let text = FileManager.default.contents(atPath: attributes) else { throw AIToolsChangeBlock.unreadable }
        guard !SkillGitCommitContent.converts(String(decoding: text, as: UTF8.self)) else {
            throw AIToolsChangeBlock.repositoryHooks
        }
    }

    /// Compares every file with the commit, those Git is told to ignore included: a fast-forward would
    /// overwrite an ignored file without a word.
    private static func requireClean(_ repository: String, data: String, _ command: SkillGitCommand) async throws {
        guard try !unfinished.contains(where: { try kind(of: data + "/" + $0) != nil }) else {
            throw AIToolsChangeBlock.localChanges
        }
        let whole = AIToolsSkill(
            name: "", agent: nil, origin: .gitCopy(repository: repository), folder: repository, isLink: false
        )
        let state = await AIToolsSkillLocalChanges(runner: command.runner, git: command.git).state(of: whole)
        try Task.checkCancellation()
        switch state {
        case .unchanged: break
        case .changed: throw AIToolsChangeBlock.localChanges
        case .noBasis(let reason): throw AIToolsChangeBlock.noBasis(reason)
        }
        let index = ["diff-index", "--cached", "--quiet", "HEAD"]
        let result = try await command.run(index, in: repository)
        switch result.exitCode {
        case 0: return
        case 1: throw AIToolsChangeBlock.localChanges
        default: throw SkillGitCommand.failure(of: index, result)
        }
    }

    /// `nil` only when nothing is there.
    private static func kind(of path: String) throws -> mode_t? {
        var status = stat()
        if lstat(path, &status) == 0 { return status.st_mode & S_IFMT }
        guard errno == ENOENT || errno == ENOTDIR else { throw AIToolsChangeBlock.unreadable }
        return nil
    }

    private static func names(in folder: String) throws -> [String] {
        guard try kind(of: folder) != nil else { return [] }
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder)
        } catch {
            throw AIToolsChangeBlock.unreadable
        }
    }
}
