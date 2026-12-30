import Foundation

/// Updates a skill that is the user's own Git clone, by a fast-forward to the one commit the user
/// approved. The change cannot be taken back by Wega.
///
/// The source is only ever asked from a temporary repository of Wega's own, so a read leaves the
/// clone byte for byte as it was, and the clone's configuration never takes part in a transfer.
public struct SkillGitChangeProvider: AIToolsChangeProviding {
    /// Whose skills the update was tried with; `nil` is the shared folder. Any other agent is refused.
    private static let checkedAgents: Set<AIToolsAgent?> = [nil, .claudeCode]

    private let home: URL
    private let inventory: SkillInventory
    private let command: SkillGitCommand?
    private let transports: Set<String>
    private let temporary: URL

    /// `git` is `nil` when starting it would open the installer of the Command Line Tools.
    public init(home: URL, git: URL?, runner: any ProcessRunning = ProcessRunner()) {
        self.init(
            home: home, git: git, runner: runner, transports: ["https", "ssh"],
            temporary: FileManager.default.temporaryDirectory
        )
    }

    init(home: URL, git: URL?, runner: any ProcessRunning, transports: Set<String>, temporary: URL) {
        self.home = home
        inventory = SkillInventory(home: home)
        command = git.map { SkillGitCommand(runner: runner, git: $0) }
        self.transports = transports
        self.temporary = temporary
    }

    public func finding(for target: AIToolsChangeTarget) async throws -> AIToolsChangeFinding {
        guard case .update(let item) = target, case .skill(_, let agent) = item, Self.checkedAgents.contains(agent) else {
            return .blocked(.notSupported)
        }
        do {
            let copy = try await workingCopy(of: item)
            guard !liesInProject(copy.repository) else { return .blocked(.notSupported) }
            return try await withMirror(of: copy) { mirror in
                guard try await mirror.tip() != copy.head else { return .nothingToUpdate }
                let candidate = try await mirror.fetch()
                guard candidate != copy.head else { return .nothingToUpdate }
                guard try await mirror.leads(from: copy.head, to: candidate) else { return .blocked(.diverged) }
                let content = try await SkillGitCommitContent.read(candidate, in: mirror.path, mirror.command)
                try content.requireOnlyThisSkill()
                guard content.holdsSkill else { return .blocked(.sourceGone) }
                return .ready(AIToolsChangePlan(
                    target: target, item: item, method: .git,
                    installed: AIToolsChangeState(revision: copy.head),
                    candidate: AIToolsChangeState(revision: candidate),
                    consents: [.uncheckedContent], evidence: [copy.fingerprint]
                ))
            }
        } catch let block as AIToolsChangeBlock {
            return .blocked(block)
        }
    }

    public func perform(
        _ plan: AIToolsChangePlan, operation: UUID, progress: @escaping @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd {
        guard plan.method == .git, plan.target == .update(plan.item),
              let approved = plan.candidate?.revision, let installed = plan.installed.revision
        else { return .failed }
        do {
            let copy = try await workingCopy(of: plan.item)
            guard copy.head == installed, plan.evidence == [copy.fingerprint] else { return .failed }
            return try await withMirror(of: copy) { mirror in
                _ = try await mirror.fetch()
                guard try await mirror.leads(from: installed, to: approved) else { return .failed }
                try await mirror.hand(approved, to: copy)
                guard try await workingCopy(of: plan.item) == copy else { return .failed }
                try Task.checkCancellation()
                // Git stopped halfway would leave the skill in pieces, and this step is short.
                return try await Task { try await mirror.fastForward(copy, to: approved) }.value ? .done : .failed
            }
        } catch {
            if Task.isCancelled || error is CancellationError { return .stopped }
            return error as? AIToolsChangeBlock == .offline ? .connectionLost : .failed
        }
    }

    public func state(after plan: AIToolsChangePlan) async throws -> AIToolsChangeState? {
        guard let copy = try await readableCopy(of: plan.item), plan.evidence == [copy.fingerprint] else { return nil }
        return AIToolsChangeState(revision: copy.head)
    }

    public func state(of item: AIToolsItem) async throws -> AIToolsChangeState? {
        try await readableCopy(of: item).map { AIToolsChangeState(revision: $0.head) }
    }

    // MARK: - Private

    /// Whether the clone lies in a skills folder that is not one of the home folder's, so in a
    /// project's, whose files an update would change.
    private func liesInProject(_ folder: String) -> Bool {
        let parent = URL(filePath: folder, directoryHint: .notDirectory).deletingLastPathComponent().path
        return SkillInventory.skillFolders.contains { place in
            guard parent.hasSuffix("/" + place.path) else { return false }
            guard let own = realpath(home.appending(path: place.path).path, nil) else { return true }
            defer { free(own) }
            return parent != String(cString: own)
        }
    }

    private func readableCopy(of item: AIToolsItem) async throws -> SkillGitWorkingCopy? {
        do {
            return try await workingCopy(of: item)
        } catch is AIToolsChangeBlock {
            return nil
        }
    }

    private func workingCopy(of item: AIToolsItem) async throws -> SkillGitWorkingCopy {
        guard case .skill(let name, let agent) = item else { throw AIToolsChangeBlock.notSupported }
        let places = try await inventory.global().skills.filter { skill in
            if case .plugin = skill.origin { return false }
            return skill.name == name && skill.agent == agent
        }
        guard let skill = places.first else { throw AIToolsChangeBlock.itemMissing }
        switch skill.origin {
        case .gitCopy(let repository):
            guard let command else { throw AIToolsChangeBlock.toolMissing }
            guard repository == skill.folder else { throw AIToolsChangeBlock.repositoryShared }
            return try await .read(repository, transports: transports, command)
        case nil: throw AIToolsChangeBlock.noBasis(.originUnknown)
        case .skillsCLI, .plugin, .copiedFolder: throw AIToolsChangeBlock.notSupported
        }
    }

    private func withMirror<Result: Sendable>(
        of copy: SkillGitWorkingCopy, _ body: (SkillGitMirror) async throws -> Result
    ) async throws -> Result {
        guard let command else { throw AIToolsChangeBlock.toolMissing }
        let folder = temporary.appending(path: "wega-skill-git-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw AIToolsChangeBlock.unreadable
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        let mirror = SkillGitMirror(path: folder.path, source: copy.source, transports: transports, command: command)
        try await mirror.create()
        return try await body(mirror)
    }
}
