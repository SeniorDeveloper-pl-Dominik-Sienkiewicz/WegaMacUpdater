import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Update of a skill in the user's own Git clone")
struct SkillGitChangeProviderTests {
    // MARK: - A clean copy behind its source

    @Test func aCleanCopyBehindItsSourceGetsAPlanForExactlyTheCommitSeen() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        let old = try await sandbox.head(of: sandbox.skill)
        let new = try await sandbox.publish(["SKILL.md": "two\n"])
        let before = try sandbox.contents()

        let plan = try await sandbox.readyPlan()

        #expect(plan.target == .update(SkillGitSandbox.item))
        #expect(plan.item == SkillGitSandbox.item)
        #expect(plan.method == .git)
        #expect(plan.installed == AIToolsChangeState(revision: old))
        #expect(plan.candidate == AIToolsChangeState(revision: new))
        #expect(plan.consents == [.uncheckedContent])
        #expect(plan.recovery == nil)
        #expect(try sandbox.contents() == before)
        #expect(try sandbox.leftovers().isEmpty)
        #expect(try await sandbox.finding() == .ready(plan))
    }

    @Test func aCopyAtTheTipOfItsSourceHasNothingToUpdate() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        let before = try sandbox.contents()

        #expect(try await sandbox.finding() == .nothingToUpdate)
        #expect(try sandbox.contents() == before)
    }

    @Test func aShallowCopyIsUpdatedToo() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        try FileManager.default.removeItem(at: sandbox.skill)
        try await sandbox.git(
            ["clone", "--quiet", "--depth", "1", "file://" + sandbox.source.path, sandbox.skill.path], in: sandbox.base
        )
        let new = try await sandbox.publish(["SKILL.md": "three\n"])

        let plan = try await sandbox.readyPlan()
        #expect(await sandbox.perform(plan) == .done)
        #expect(try await sandbox.provider().state(after: plan) == AIToolsChangeState(revision: new))
    }

    // MARK: - Copies that stay with the user

    @Test(arguments: Obstacle.all)
    func aCopyWithAnObstacleIsLeftAlone(obstacle: Obstacle) async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        try await obstacle.put(sandbox)
        let before = try sandbox.contents()

        #expect(try await sandbox.finding() == .blocked(obstacle.block))
        #expect(try sandbox.contents() == before)
        #expect(try sandbox.leftovers().isEmpty)
    }

    @Test func aSkillInsideALargerRepositoryIsShared() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try FileManager.default.removeItem(at: sandbox.skill)
        try await sandbox.publish(["skills/notes/SKILL.md": "one\n"])
        let clone = sandbox.home.appending(path: "code/tools")
        try await sandbox.git(["clone", "--quiet", sandbox.source.path, clone.path], in: sandbox.base)
        try FileManager.default.createSymbolicLink(at: sandbox.skill, withDestinationURL: clone.appending(path: "skills/notes"))
        try await sandbox.publish(["README.md": "new\n"])

        #expect(try await sandbox.finding() == .blocked(.repositoryShared))
    }

    @Test(arguments: [
        (["extra/SKILL.md": "x\n"], AIToolsChangeBlock.repositoryShared),
        ([".claude-plugin/plugin.json": "{}\n"], .repositoryShared),
        ([".gitattributes": "# note\n*.bin filter=lfs diff=lfs\n"], .repositoryHooks),
    ] as [([String: String], AIToolsChangeBlock)])
    func whatTheNewCommitBringsIsJudgedToo(files: [String: String], block: AIToolsChangeBlock) async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(files)
        let before = try sandbox.contents()

        #expect(try await sandbox.finding() == .blocked(block))
        #expect(try sandbox.contents() == before)
    }

    @Test func aSourceThatNoLongerHoldsTheSkillIsGone() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try FileManager.default.removeItem(at: sandbox.source.appending(path: "SKILL.md"))
        try await sandbox.commit(in: sandbox.source)

        #expect(try await sandbox.finding() == .blocked(.sourceGone))
    }

    @Test func anotherKindOfSkillOrTargetIsNotSupported() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try FileManager.default.removeItem(at: sandbox.skill.appending(path: ".git"))
        let provider = sandbox.provider()

        #expect(try await provider.finding(for: .update(SkillGitSandbox.item)) == .blocked(.notSupported))
        #expect(try await provider.finding(for: .undo(UUID())) == .blocked(.notSupported))
        #expect(try await provider.finding(for: .update(.uvTool(name: "ruff"))) == .blocked(.notSupported))
        #expect(try await provider.finding(for: .update(.skill(name: "other", agent: .claudeCode))) == .blocked(.itemMissing))
        #expect(sandbox.runner.requests.isEmpty)
    }

    @Test func withoutGitTheToolIsMissing() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }

        #expect(try await sandbox.provider(git: nil).finding(for: .update(SkillGitSandbox.item)) == .blocked(.toolMissing))
    }

    @Test func aCloneInTheSharedFolderGetsAPlan() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        try sandbox.move(to: ".agents/skills/notes")
        let item = AIToolsItem.skill(name: "notes", agent: nil)

        guard case .ready(let plan) = try await sandbox.provider().finding(for: .update(item)) else {
            Issue.record("no plan for the shared folder")
            return
        }
        #expect(plan.item == item)
    }

    @Test(arguments: [(AIToolsAgent.geminiCLI, ".gemini/skills/notes"), (.cursor, ".cursor/skills/notes")])
    func aCloneInAFolderTheUpdateWasNotCheckedWithIsRefusedButStillRead(agent: AIToolsAgent, folder: String) async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        try sandbox.move(to: folder)
        let item = AIToolsItem.skill(name: "notes", agent: agent)

        #expect(try await sandbox.provider().finding(for: .update(item)) == .blocked(.notSupported))
        #expect(sandbox.runner.requests.isEmpty)
        #expect(try await sandbox.provider().state(of: item) != nil)
    }

    @Test func neitherOfTwoCursorClonesOfOneNameIsPicked() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        try sandbox.move(to: ".cursor/skills/first/notes")
        try await sandbox.git(
            ["clone", "--quiet", sandbox.source.path, sandbox.home.appending(path: ".cursor/skills/second/notes").path],
            in: sandbox.base
        )
        let item = AIToolsItem.skill(name: "notes", agent: .cursor)

        #expect(try await sandbox.provider().finding(for: .update(item)) == .blocked(.notSupported))
        #expect(sandbox.runner.requests.isEmpty)
    }

    @Test func aCloneThatLiesInAProjectsSkillsFolderIsRefused() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        try sandbox.move(to: "work/app/.agents/skills/notes")
        try FileManager.default.createSymbolicLink(
            at: sandbox.skill, withDestinationURL: sandbox.home.appending(path: "work/app/.agents/skills/notes")
        )

        #expect(try await sandbox.finding() == .blocked(.notSupported))
        #expect(try await sandbox.provider().state(of: SkillGitSandbox.item) != nil)
    }

    @Test func aCloneLinkedFromElsewhereIsStillUpdated() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        try sandbox.move(to: "code/notes")
        try FileManager.default.createSymbolicLink(
            at: sandbox.skill, withDestinationURL: sandbox.home.appending(path: "code/notes")
        )

        _ = try await sandbox.readyPlan()
    }

    // MARK: - The source

    @Test func aRemovedSourceIsGoneAndNothingIsRemovedHere() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        let before = try sandbox.contents()
        try FileManager.default.removeItem(at: sandbox.source)

        #expect(try await sandbox.finding() == .blocked(.sourceGone))
        #expect(try sandbox.contents() == before)
    }

    @Test func aRemovedBranchIsGone() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.git(["branch", "--move", "main", "next"], in: sandbox.source)

        #expect(try await sandbox.finding() == .blocked(.sourceGone))
    }

    @Test(arguments: [
        ("fatal: unable to access 'https://host/x.git/': Could not resolve host: host", AIToolsChangeBlock.offline),
        ("ssh: Could not resolve hostname host: nodename nor servname provided, or not known", .offline),
        ("ssh: connect to host host port 22: Network is unreachable", .offline),
        ("fatal: could not read Username for 'https://host': terminal prompts disabled", .accessDenied),
        ("fatal: Authentication failed for 'https://host/x.git/'", .accessDenied),
        ("fatal: unable to access 'https://host/x.git/': The requested URL returned error: 403", .accessDenied),
        ("git@host: Permission denied (publickey).", .accessDenied),
        ("ERROR: Repository not found.", .accessDenied),
        ("fatal: repository 'https://host/x.git/' not found", .accessDenied),
        ("fatal: '/srv/x.git' does not appear to be a git repository", .sourceGone),
        ("Host key verification failed.", .unreadable),
        ("fatal: unable to access 'https://host/x.git/': Failed to connect to host port 443", .unreadable),
        ("remote: Could not resolve host: host", .unreadable),
        ("fatal: unable to access 'https://host/Permission denied (publickey)/': SSL error", .unreadable),
        ("", .unreadable),
    ])
    func theCauseIsNamedOnlyWhenGitNamesIt(message: String, block: AIToolsChangeBlock) async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        let before = try sandbox.contents()
        sandbox.runner.answer("ls-remote", ProcessResult(exitCode: 128, stdout: "", stderr: message + "\n"))

        #expect(try await sandbox.finding() == .blocked(block))
        #expect(try sandbox.contents() == before)
    }

    @Test func onlyEncryptedSourcesWithoutASavedPasswordAreAskedByDefault() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        let provider = SkillGitChangeProvider(home: sandbox.home, git: SkillGitSandbox.git, runner: sandbox.runner)
        for address in [
            sandbox.source.path, "file://\(sandbox.source.path)", "http://host/x.git", "git://host/x.git", "../x",
            "https://name:word@host/x.git", "https://token@host/x.git", "https://host/x.git?key=1", "ssh://name:word@host/x",
            "-oProxyCommand=x:y", "ssh://-oProxyCommand=x/y",
        ] {
            try await sandbox.git(["config", "remote.origin.url", address], in: sandbox.skill)
            #expect(try await provider.finding(for: .update(SkillGitSandbox.item)) == .blocked(.notSupported), "\(address)")
        }
        #expect(!sandbox.runner.requests.contains { SkillGitRecordingRunner.command(of: $0) == "ls-remote" })

        sandbox.runner.answer("ls-remote", ProcessResult(exitCode: 1, stdout: "", stderr: ""))
        for address in ["https://host/x.git", "ssh://git@host/x.git", "git@host:x.git", "host:x.git"] {
            try await sandbox.git(["config", "remote.origin.url", address], in: sandbox.skill)
            #expect(try await provider.finding(for: .update(SkillGitSandbox.item)) == .blocked(.unreadable), "\(address)")
        }
    }

    // MARK: - The change

    @Test func theCopyEndsAtTheApprovedCommitWhenTheSourceMovedOn() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        let approved = try await sandbox.publish(["SKILL.md": "two\n", "added.md": "new\n"])
        let plan = try await sandbox.readyPlan()
        try await sandbox.publish(["SKILL.md": "three\n"])

        #expect(await sandbox.perform(plan) == .done)

        #expect(try await sandbox.head(of: sandbox.skill) == approved)
        #expect(try String(contentsOf: sandbox.skill.appending(path: "SKILL.md"), encoding: .utf8) == "two\n")
        #expect(try await sandbox.git(["symbolic-ref", "HEAD"], in: sandbox.skill) == "refs/heads/main")
        #expect(try await sandbox.git(["rev-parse", "refs/remotes/origin/main"], in: sandbox.skill) == approved)
        #expect(try await sandbox.git(["status", "--porcelain"], in: sandbox.skill) == "")
        #expect(try await sandbox.provider().state(after: plan) == plan.candidate)
        #expect(try await sandbox.provider().state(of: plan.item) == plan.candidate)
        #expect(try sandbox.leftovers().isEmpty)
    }

    @Test func aCommitTheSourceTookBackIsNotInstalled() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        let plan = try await sandbox.readyPlan()
        try await sandbox.git(["reset", "--quiet", "--hard", "HEAD~1"], in: sandbox.source)
        let before = try sandbox.contents()

        #expect(await sandbox.perform(plan) == .failed)
        #expect(try sandbox.contents() == before)
    }

    @Test func anEditOrAHookThatAppearsDuringTheDownloadStopsTheChange() async throws {
        for file in ["SKILL.md", ".git/hooks/post-merge"] {
            let sandbox = try await SkillGitSandbox()
            defer { sandbox.remove() }
            try await sandbox.publish(["SKILL.md": "two\n"])
            let plan = try await sandbox.readyPlan()
            sandbox.runner.before("update-ref") { try sandbox.write([file: "mine\n"], in: sandbox.skill) }

            #expect(await sandbox.perform(plan) == .failed)
            #expect(try await sandbox.head(of: sandbox.skill) == plan.installed.revision)
            #expect(try String(contentsOf: sandbox.skill.appending(path: file), encoding: .utf8) == "mine\n")
        }
    }

    @Test func aHookThatAppearsRightBeforeTheChangeDoesNotRun() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        let plan = try await sandbox.readyPlan()
        let ran = sandbox.base.appending(path: "ran")
        sandbox.runner.before("merge") {
            let hook = sandbox.skill.appending(path: ".git/hooks/post-merge")
            try sandbox.write(["post-merge": "#!/bin/sh\ntouch '\(ran.path)'\n"], in: hook.deletingLastPathComponent())
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        }

        #expect(await sandbox.perform(plan) == .done)
        #expect(!FileManager.default.fileExists(atPath: ran.path))
        #expect(try await sandbox.head(of: sandbox.skill) == plan.candidate?.revision)
    }

    @Test func aStoppedChangeLeavesTheCopyAsItWas() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        let plan = try await sandbox.readyPlan()
        sandbox.runner.before("update-ref") { withUnsafeCurrentTask { $0?.cancel() } }

        #expect(await Task { await sandbox.perform(plan) }.value == .stopped)
        #expect(try await sandbox.head(of: sandbox.skill) == plan.installed.revision)
        #expect(try sandbox.leftovers().isEmpty)
    }

    @Test func anEditOrAnotherBranchAfterTheChangeGivesNoState() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        let plan = try await sandbox.readyPlan()
        #expect(await sandbox.perform(plan) == .done)

        try sandbox.write(["mine.md": "x\n"], in: sandbox.skill)
        #expect(try await sandbox.provider().state(after: plan) == nil)
        try FileManager.default.removeItem(at: sandbox.skill.appending(path: "mine.md"))
        #expect(try await sandbox.provider().state(after: plan) == plan.candidate)
        try await sandbox.git(["switch", "--quiet", "--create", "other", "--track", "origin/main"], in: sandbox.skill)
        #expect(try await sandbox.provider().state(after: plan) == nil)
    }

    // MARK: - What Git is told and what is kept

    @Test func gitCannotAskRunHooksOrReachMoreThanItNeeds() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        let plan = try await sandbox.readyPlan()
        #expect(await sandbox.perform(plan) == .done)

        for request in sandbox.runner.requests {
            let command = SkillGitRecordingRunner.command(of: request)
            #expect(request.executableURL == SkillGitSandbox.git)
            #expect(request.outputLogging == .suppressed && request.standardInput == .nullDevice)
            #expect(!request.inheritParentEnvironment && request.timeout != nil && request.idleTimeout != nil)
            #expect(request.environment["GIT_TERMINAL_PROMPT"] == "0")
            #expect(request.environment["GIT_CONFIG_GLOBAL"] == "/dev/null" && request.environment["GIT_CONFIG_NOSYSTEM"] == "1")
            #expect(request.arguments.contains("core.hooksPath=/dev/null"))
            #expect(!request.arguments.contains { $0.contains(sandbox.marker) })
            let isInCopy = request.arguments.contains(sandbox.skill.path)
            let reachesSource = request.environment.values.contains { $0.contains(sandbox.marker) }
            #expect(!(isInCopy && reachesSource), "\(command)")
            if reachesSource {
                #expect(request.environment["LC_ALL"] == "C" && request.arguments.contains("credential.helper="))
                let ssh = try #require(request.environment["GIT_SSH_COMMAND"])
                for option in ["BatchMode=yes", "StrictHostKeyChecking=yes", "UpdateHostKeys=no", "IdentityAgent=none"] {
                    #expect(ssh.contains(option))
                }
                #expect(request.environment["SSH_ASKPASS_REQUIRE"] == "never")
            } else {
                #expect(request.environment["GIT_ALLOW_PROTOCOL"] == (isInCopy && command == "fetch" ? "file" : ""))
            }
        }
    }

    @Test func theAddressReachesNoPlanJournalOrLog() async throws {
        let sandbox = try await SkillGitSandbox()
        defer { sandbox.remove() }
        try await sandbox.publish(["SKILL.md": "two\n"])
        let storage = Storage()
        let provider = sandbox.provider()
        let executor = AIToolsChangeExecutor(
            provider: { _ in provider }, copies: NoCopies(), journal: AIToolsOperationJournal(storage: storage)
        )
        let plan = try await sandbox.readyPlan()

        #expect(await executor.run(plan, consents: [.uncheckedContent]) { _ in } == .ended(.updated, command: .done))
        try FileManager.default.removeItem(at: sandbox.source)
        #expect(await executor.run(plan, consents: [.uncheckedContent]) { _ in } == .notStarted(.blocked(.sourceGone)))

        let saved = String(decoding: try #require(storage.read()), as: UTF8.self)
        let logged = await MainActor.run { LogStore.shared.entries.map { String(describing: $0) } }
        for text in [String(reflecting: plan), saved] + logged {
            #expect(!text.contains(sandbox.marker))
            #expect(!text.contains(sandbox.skill.path))
        }
    }
}

extension SkillGitSandbox {
    func move(to folder: String) throws {
        let target = home.appending(path: folder)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: skill, to: target)
    }

    func perform(_ plan: AIToolsChangePlan) async -> AIToolsChangeCommandEnd {
        await provider().perform(plan, operation: UUID()) { _ in }
    }
}

struct Obstacle: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let block: AIToolsChangeBlock
    let put: @Sendable (SkillGitSandbox) async throws -> Void

    private init(_ name: String, _ block: AIToolsChangeBlock, _ put: @escaping @Sendable (SkillGitSandbox) async throws -> Void) {
        testDescription = name
        self.block = block
        self.put = put
    }

    private static func file(_ path: String, _ block: AIToolsChangeBlock) -> Obstacle {
        Obstacle(path, block) { try $0.write([path: "x\n"], in: $0.skill) }
    }

    private static func setting(_ key: String, _ value: String, _ block: AIToolsChangeBlock = .repositoryHooks) -> Obstacle {
        Obstacle(key, block) { try await $0.git(["config", key, value], in: $0.skill) }
    }

    static let all: [Obstacle] = [
        file("SKILL.md", .localChanges),
        file("untracked.md", .localChanges),
        Obstacle("ignored file", .localChanges) {
            try $0.write([".git/info/exclude": "cache\n", "cache": "x\n"], in: $0.skill)
        },
        Obstacle("change only in the index", .localChanges) {
            try $0.write(["SKILL.md": "mine\n"], in: $0.skill)
            try await $0.git(["add", "SKILL.md"], in: $0.skill)
            try $0.write(["SKILL.md": "one\n"], in: $0.skill)
        },
        Obstacle("unfinished merge", .localChanges) {
            try $0.write([".git/MERGE_HEAD": try await $0.head(of: $0.source) + "\n"], in: $0.skill)
        },
        Obstacle("detached", .noTrackedBranch) { try await $0.git(["switch", "--quiet", "--detach"], in: $0.skill) },
        Obstacle("branch without a source", .noTrackedBranch) {
            try await $0.git(["switch", "--quiet", "--create", "mine"], in: $0.skill)
        },
        Obstacle("branch that tracks a local one", .noTrackedBranch) {
            try await $0.git(["switch", "--quiet", "--create", "mine", "--track", "main"], in: $0.skill)
        },
        Obstacle("local commit", .diverged) {
            try $0.write(["SKILL.md": "mine\n"], in: $0.skill)
            try await $0.commit(in: $0.skill)
        },
        Obstacle("local commit on top of the source", .diverged) {
            try await $0.git(["pull", "--quiet", "--ff-only"], in: $0.skill)
            try await $0.commit(in: $0.skill)
        },
        Obstacle("second skill", .repositoryShared) {
            try $0.write(["more/skill.md": "x\n"], in: $0.skill)
            try await $0.commit(in: $0.skill)
        },
        Obstacle("content of an agent", .repositoryShared) {
            try $0.write([".claude/settings.json": "{}\n"], in: $0.skill)
            try await $0.commit(in: $0.skill)
        },
        Obstacle("has a linked worktree", .repositoryShared) {
            try await $0.git(["worktree", "add", "--quiet", "-b", "side", $0.base.appending(path: "side").path], in: $0.skill)
        },
        Obstacle("is a linked worktree", .repositoryShared) {
            try await $0.git(["switch", "--quiet", "--create", "side"], in: $0.skill)
            let main = $0.home.appending(path: "main")
            try FileManager.default.moveItem(at: $0.skill, to: main)
            try await $0.git(["worktree", "add", "--quiet", $0.skill.path, "main"], in: main)
        },
        Obstacle("lies in another repository", .repositoryShared) {
            try await $0.git(["init", "--quiet"], in: $0.home.appending(path: ".claude"))
        },
        file(".git/hooks/post-merge", .repositoryHooks),
        file(".git/hooks/reference-transaction", .repositoryHooks),
        setting("core.hooksPath", "/tmp/hooks"),
        setting("core.fsmonitor", "/tmp/monitor"),
        setting("filter.x.smudge", "cat"),
        setting("merge.x.driver", "true"),
        setting("hook.x.command", "true"),
        setting("include.path", "/tmp/more"),
        setting("credential.https://host.helper", "!true"),
        setting("url.ext::sh.insteadOf", "/"),
        setting("remote.origin.uploadpack", "/tmp/pack"),
        setting("branch.main.mergeOptions", "--no-ff"),
        setting("remote.origin.url", "ext::sh -c true"),
        Obstacle("filter attribute", .repositoryHooks) {
            try $0.write([".git/info/attributes": "*.md filter=x\n"], in: $0.skill)
        },
    ]
}

private final class Storage: UpdateJournalStorage {
    private let data = Mutex<Data?>(nil)
    func read() -> Data? { data.withLock { $0 } }
    func write(_ data: Data) { self.data.withLock { $0 = data } }
}

private struct NoCopies: AIToolsRecoveryCopying {
    func makeCopy(of scope: AIToolsRecoveryScope, for operation: UUID) async throws(AIToolsChangeBlock) {}
    func rememberResult(of scope: AIToolsRecoveryScope, for operation: UUID, verified: AIToolsChangeState?) async {}
}
