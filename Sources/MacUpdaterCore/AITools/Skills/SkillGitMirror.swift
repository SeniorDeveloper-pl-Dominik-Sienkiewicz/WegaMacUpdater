import Foundation

/// A temporary bare repository of Wega's own, which holds the history of the tracked branch.
struct SkillGitMirror: Sendable {
    private static let candidate = "refs/heads/candidate"
    private static let approved = "refs/heads/approved"
    /// Nothing but the named branch comes, and nothing else is written or started.
    private static let fetch = [
        "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--no-auto-maintenance", "--no-recurse-submodules"
    ]

    let path: String
    let source: SkillGitConfiguration.Source
    let transports: Set<String>
    let command: SkillGitCommand

    private var reach: SkillGitCommand.Reach { .source(address: source.address, transports: transports) }

    func create() async throws {
        _ = try await command.answer(["init", "--quiet", "--bare", "--template="], in: path)
    }

    /// The commit the tracked branch points at, without fetching anything.
    func tip() async throws -> String {
        let arguments = ["ls-remote", "--quiet", "--exit-code", "source", source.branch]
        let result = try await command.run(arguments, in: path, reach: reach)
        // The source answered, and has no such branch.
        if result.exitCode == 2 { throw AIToolsChangeBlock.sourceGone }
        guard result.exitCode == 0 else { throw SkillGitCommand.failure(of: arguments, result) }
        let lines = result.stdout.split(separator: "\n").map { $0.split(separator: "\t") }
        guard let line = lines.first(where: { $0.count == 2 && $0[1] == source.branch }) else {
            throw AIToolsChangeBlock.sourceGone
        }
        return String(line[0])
    }

    /// Fetches the tracked branch and gives the commit it points at.
    func fetch() async throws -> String {
        _ = try await command.answer(Self.fetch + ["source", "+\(source.branch):\(Self.candidate)"], in: path, reach: reach)
        let commit = try await command.answer(["rev-parse", "--verify", "--quiet", Self.candidate + "^{commit}"], in: path)
        return commit.trimmingCharacters(in: .newlines)
    }

    /// Whether `new` is in the fetched history and only adds to `old`.
    func leads(from old: String, to new: String) async throws -> Bool {
        for (older, newer) in [(old, new), (new, Self.candidate)] {
            let arguments = ["merge-base", "--is-ancestor", older, newer]
            let result = try await command.run(arguments, in: path)
            switch result.exitCode {
            case 0: continue
            // 128: the history does not hold the commit at all.
            case 1, 128: return false
            default: throw SkillGitCommand.failure(of: arguments, result)
            }
        }
        return true
    }

    /// Puts the objects of `commit` into the user's clone. None of its branches moves.
    func hand(_ commit: String, to copy: SkillGitWorkingCopy) async throws {
        _ = try await command.answer(["update-ref", Self.approved, commit], in: path)
        _ = try await command.answer(Self.fetch + [path, Self.approved], in: copy.repository, reach: .disk)
    }

    func fastForward(_ copy: SkillGitWorkingCopy, to commit: String) async throws -> Bool {
        let merge = ["merge", "--ff-only", "--quiet", "--no-stat", "--no-autostash", commit]
        guard try await command.run(merge, in: copy.repository).exitCode == 0 else { return false }
        // Without this Git would call the updated clone ahead of its source. Git refuses it when the
        // clone already knows of a later commit, which is as good.
        let tracking = "\(Self.approved):refs/remotes/\(source.remote)/\(source.branch.dropFirst("refs/heads/".count))"
        _ = try? await command.run(Self.fetch + [path, tracking], in: copy.repository, reach: .disk)
        return true
    }
}
