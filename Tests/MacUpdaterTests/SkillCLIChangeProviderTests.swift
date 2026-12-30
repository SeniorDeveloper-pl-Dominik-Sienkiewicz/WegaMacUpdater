import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Updating one skill with the Skills CLI")
struct SkillCLIChangeProviderTests {
    typealias Sandbox = SkillCLISandbox

    // MARK: - The plan

    @Test(arguments: Sandbox.Source.allCases)
    func anOutdatedSkillGivesAPlanWithItsCopyAndConsent(source: Sandbox.Source) async throws {
        let sandbox = try Sandbox(source)
        defer { sandbox.tearDown() }

        let plan = try await sandbox.plan()

        #expect(plan.target == Sandbox.target)
        #expect(plan.method == .skillsCLI)
        #expect(plan.installed == AIToolsChangeState(revision: source.old))
        #expect(plan.candidate == AIToolsChangeState(revision: source.new))
        #expect(plan.consents == [.uncheckedContent])
        #expect(plan.recovery == AIToolsRecoveryMaterial(
            folder: sandbox.url(".agents/skills/demo").path, lockFile: sandbox.url(".agents/.skill-lock.json").path, lockKey: "demo"
        ))
        #expect(try await sandbox.plan() == plan)
    }

    @Test func aReadWritesNothingAndAsksOnlyForTheOneSkillOfTheUsersOwnScope() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        let before = sandbox.fixture.fingerprint()

        _ = try await sandbox.plan()

        #expect(sandbox.fixture.fingerprint() == before)
        #expect(sandbox.commands == [["check", "demo", "-g", "--json"]])
    }

    @Test func whatTheSourceStillHoldsNeedsNoUpdate() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        sandbox.setCheck(Sandbox.answer("up_to_date", ["hash": sandbox.source.old]))

        #expect(try await sandbox.finding() == .nothingToUpdate)
    }

    @Test func anAnswerThatProvesNothingBlocks() async throws {
        let old = Sandbox.Source.github.old, new = Sandbox.Source.github.new
        let cases: [(String, AIToolsChangeBlock)] = [
            (Sandbox.answer("failed", ["error": "Failed to check skills from \(Sandbox.secret)/one"]), .unreadable),
            (Sandbox.answer("skipped", ["reason": "Deleted upstream"]), .sourceGone),
            (Sandbox.answer("skipped", ["reason": "Local path"]), .notSupported),
            (Sandbox.answer("missing"), .itemMissing),
            (Sandbox.answer("modified"), .localChanges),
            (Sandbox.answer("up_to_date", ["hash": new]), .unreadable),
            (Sandbox.answer("outdated", ["hash": old]), .unreadable),
            (Sandbox.answer("outdated", ["hash": old, "latestHash": old]), .unreadable),
            (Sandbox.answer("outdated", ["hash": old, "latestHash": "/Users/someone"]), .unreadable),
            (Sandbox.answer("outdated", ["hash": old, "latestHash": new], name: "other"), .unreadable),
            (Sandbox.answer("outdated", ["hash": old, "latestHash": new], scope: "project"), .unreadable),
            ("[]", .unreadable),
            ("", .unreadable),
        ]
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        for (answer, block) in cases {
            sandbox.setCheck(answer)
            #expect(try await sandbox.finding() == .blocked(block), "\(answer)")
        }
    }

    // MARK: - The program

    @Test func onlyTheCheckedVersionMayWriteAndReadingGoesOn() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        for version in ["1.13.0", "1.13.2", "2.0.0"] {
            try sandbox.writePackage(version: version)
            #expect(try await sandbox.finding() == .blocked(.toolVersionUnchecked))
        }
        #expect(sandbox.requests.isEmpty)
        #expect(try await SkillInventory(home: sandbox.fixture.home).global().skills.map(\.name) == ["demo", "other"])
        #expect(try await sandbox.provider().state(of: Sandbox.item) == .init(revision: sandbox.source.old))
    }

    @Test func aProgramThatIsMissingOrNotThePackageBlocks() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        #expect(try await sandbox.provider(hasGit: false).finding(for: Sandbox.target) == .blocked(.toolMissing))
        for version in ["v22.19.9\n", "v18.0.0\n", "", "24.22.3"] {
            sandbox.setNode(version)
            #expect(try await sandbox.finding() == .blocked(.toolVersionUnchecked))
        }
        try sandbox.writePackage(version: "1.13.1", name: "other-skills")
        #expect(try await sandbox.finding() == .blocked(.toolVersionUnchecked))
        try sandbox.writePackage(version: "1.13.1")
        try sandbox.fixture.remove("tools/bin/node")
        #expect(try await sandbox.finding() == .blocked(.toolMissing))
        try sandbox.fixture.remove("tools/bin/skills")
        #expect(try await sandbox.finding() == .blocked(.toolMissing))
        #expect(sandbox.commands.isEmpty)
    }

    // MARK: - The record

    @Test func aRecordThatIsMissingBrokenOrOfAnotherVersionBlocks() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        for version in [2, 4] {
            try sandbox.writeLock(["demo": sandbox.entry()], version: version)
            #expect(try await sandbox.finding() == .blocked(.recordUnreadable))
        }
        try sandbox.fixture.write("{ ", to: ".agents/.skill-lock.json")
        #expect(try await sandbox.finding() == .blocked(.recordUnreadable))
        #expect(sandbox.provider().isRecorded(Sandbox.item))
        try sandbox.fixture.remove(".agents/.skill-lock.json")
        #expect(try await sandbox.finding() == .blocked(.recordUnreadable))
        #expect(!sandbox.provider().isRecorded(Sandbox.item))
        #expect(sandbox.requests.isEmpty)
    }

    @Test func anEntryOfAKindThatWasNotTriedBlocks() async throws {
        let long = Sandbox.Source.git.old
        let cases: [([String: String?], AIToolsChangeBlock)] = [
            (["sourceType": "local"], .notSupported),
            (["sourceType": "well-known"], .notSupported),
            (["sourceType": "download"], .notSupported),
            (["sourceType": nil], .notSupported),
            (["skillPath": nil], .notSupported),
            (["ref": "main"], .notSupported),
            (["skillName": "first-name"], .notSupported),
            (["installMode": "copy"], .notSupported),
            (["skillFolderHash": nil], .noBasis(.noRecord)),
            (["skillFolderHash": ""], .noBasis(.noRecord)),
            (["skillFolderHash": "abc"], .noBasis(.unsupportedRecord)),
            (["skillFolderHash": long], .noBasis(.unsupportedRecord)),
        ]
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        for (change, block) in cases {
            try sandbox.writeLock(["demo": sandbox.entry(changing: change)])
            #expect(try await sandbox.finding() == .blocked(block), "\(change)")
        }
        try sandbox.writeLock(["other": sandbox.entry()])
        #expect(try await sandbox.finding() == .blocked(.noBasis(.noRecord)))
        try sandbox.writeLock(["Demo": sandbox.entry()])
        #expect(try await sandbox.finding() == .blocked(.notSupported))
        try sandbox.writeLock(["demo": sandbox.entry(), "Demo": sandbox.entry()])
        #expect(try await sandbox.finding() == .blocked(.notSupported))
        #expect(sandbox.requests.isEmpty)
    }

    @Test func aRecordTheCLIIsWritingBlocks() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        try sandbox.fixture.write("1:a", to: ".agents/.skill-lock.json.lock")

        #expect(try await sandbox.finding() == .blocked(.unreadable))
        #expect(sandbox.commands.isEmpty)
    }

    // MARK: - The content and its places

    @Test func aLocalChangeBlocksBeforeAnyCommand() async throws {
        for (source, block) in [(Sandbox.Source.git, AIToolsChangeBlock.localChanges), (.github, .noBasis(.differsFromRecord))] {
            let sandbox = try Sandbox(source)
            defer { sandbox.tearDown() }
            try sandbox.fixture.write("mine", to: ".agents/skills/demo/notes.md")

            #expect(try await sandbox.finding() == .blocked(block))
            #expect(sandbox.requests.isEmpty)
        }
    }

    @Test func aNameThatIsNoPlainNameNeverReachesACommand() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        let targets: [AIToolsChangeTarget] = ["-g", "../demo", "demo other", "", "*"].map { .update(.skill(name: $0, agent: nil)) }
            + [.update(.skill(name: "demo", agent: .codex)), .update(.model(name: "demo")), .undo(UUID())]
        for target in targets {
            #expect(try await sandbox.provider().finding(for: target) == .blocked(.notSupported))
        }
        #expect(try await sandbox.provider().finding(for: .update(.skill(name: "gone", agent: nil))) == .blocked(.itemMissing))
        #expect(sandbox.requests.isEmpty)
    }

    @Test func aSharedFolderReachedThroughALinkBlocks() async throws {
        for path in [".agents", ".agents/skills", ".agents/skills/demo"] {
            let sandbox = try Sandbox()
            defer { sandbox.tearDown() }
            try FileManager.default.moveItem(at: sandbox.url(path), to: sandbox.url("moved"))
            try sandbox.fixture.link(path, to: sandbox.url("moved"))

            #expect(try await sandbox.finding() == .blocked(.notSupported), "\(path)")
            #expect(sandbox.requests.isEmpty)
        }
    }

    @Test func entriesOfOtherAgentsThatAnUpdateWouldReplaceOrDeleteBlock() async throws {
        for folder in [".claude/skills", ".bob/skills", ".codex/skills", ".cursor/skills", ".config/goose/skills"] {
            let sandbox = try Sandbox()
            defer { sandbox.tearDown() }
            try sandbox.writeSkill("demo", below: folder, greeting: "By hand")
            #expect(try await sandbox.finding() == .blocked(.notSupported), "\(folder)")
            #expect(sandbox.requests.isEmpty)
        }
        for folder in [".codex/skills", ".cursor/skills", ".gemini/skills"] {
            let sandbox = try Sandbox()
            defer { sandbox.tearDown() }
            try sandbox.fixture.link("\(folder)/demo", to: sandbox.url(".agents/skills/demo"))
            #expect(try await sandbox.finding() == .blocked(.notSupported), "\(folder)")
        }
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        try sandbox.fixture.link(".claude/skills/demo", to: sandbox.url(".agents/skills/other"))
        #expect(try await sandbox.finding() == .blocked(.notSupported))
        try sandbox.fixture.remove(".claude/skills/demo")
        try sandbox.fixture.link(".claude/skills/demo", to: sandbox.url(".agents/skills/demo"))
        _ = try await sandbox.plan()
    }

    // MARK: - The command

    @Test func theUpdateNamesOneSkillAndRunsInAClosedEnvironment() async throws {
        let sandbox = try Sandbox(stateFolder: "state/skills", environment: [
            "XDG_STATE_HOME": "HOME/state", "CLAUDE_CONFIG_DIR": "HOME/claude-here", "XDG_CONFIG_HOME": "relative", "CODEX_HOME": "",
            "SSH_AUTH_SOCK": "/tmp/agent", "GITHUB_TOKEN": "token", "NODE_OPTIONS": "--require /tmp/x.js", "PATH": "/tmp",
        ])
        defer { sandbox.tearDown() }
        let plan = try await sandbox.plan()
        #expect(plan.recovery?.lockFile == sandbox.url("state/skills/.skill-lock.json").path)

        #expect(await sandbox.provider().perform(plan, operation: UUID()) { _ in } == .done)

        let request = try #require(sandbox.requests.last)
        #expect(request.executableURL.path == sandbox.url("tools/bin/node").path)
        #expect(request.arguments == [sandbox.url(Sandbox.entryPath).path, "update", "demo", "-g", "-y", "--json"])
        for each in sandbox.requests {
            #expect(!each.inheritParentEnvironment)
            #expect(each.outputLogging == .suppressed)
            #expect(each.standardInput == .nullDevice)
            #expect(each.environment == [
                "HOME": sandbox.fixture.home.path, "PATH": "\(sandbox.url("tools/bin").path):\(SystemPaths.homebrewProcessPath)",
                "XDG_STATE_HOME": sandbox.url("state").path, "CLAUDE_CONFIG_DIR": sandbox.url("claude-here").path,
                "SSH_AUTH_SOCK": "/tmp/agent", "GIT_TERMINAL_PROMPT": "0", "DISABLE_TELEMETRY": "1", "DO_NOT_TRACK": "1",
                "NODE_DISABLE_COMPILE_CACHE": "1",
            ])
        }
        #expect(try #require(request.timeout) >= 600)
        #expect(ProcessRunner.childWorkingDirectory.path == "/")
    }

    @Test func aMovedAgentFolderIsTheOneThatIsLookedAt() async throws {
        let sandbox = try Sandbox(environment: ["CLAUDE_CONFIG_DIR": "HOME/claude-here"])
        defer { sandbox.tearDown() }
        try sandbox.writeSkill("demo", below: "claude-here/skills", greeting: "By hand")

        #expect(try await sandbox.finding() == .blocked(.notSupported))
    }

    @Test func anEditMadeAfterTheReadStopsTheCommand() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        let plan = try await sandbox.plan()
        try sandbox.fixture.write("mine", to: ".agents/skills/demo/notes.md")

        #expect(await sandbox.provider().perform(plan, operation: UUID()) { _ in } == .couldNotStart)
        #expect(!sandbox.commands.contains { $0.first == "update" })
    }

    @Test func howTheCommandEndedIsReadFromItsAnswer() async throws {
        let cases: [(@Sendable (Sandbox) throws -> String, AIToolsChangeCommandEnd)] = [
            ({ _ in Sandbox.answer("failed") }, .failed),
            ({ _ in Sandbox.answer("skipped") }, .failed),
            ({ _ in Sandbox.answer("up_to_date") }, .done),
            ({ _ in Sandbox.answer("updated", name: "other") }, .unexpectedAnswer),
            ({ _ in "[]" }, .unexpectedAnswer),
            ({ _ in throw ProcessRunnerError.timedOut(seconds: 1) }, .tooLong),
            ({ _ in throw ProcessRunnerError.cancelled }, .stopped),
            ({ _ in throw CocoaError(.fileNoSuchFile) }, .couldNotStart),
        ]
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        let plan = try await sandbox.plan()
        for (update, end) in cases {
            sandbox.onUpdate(update)
            #expect(await sandbox.provider().perform(plan, operation: UUID()) { _ in } == end)
        }
    }

    @Test func aStartedUpdateIsNotStoppedInTheMiddle() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        let plan = try await sandbox.plan()
        let run = Mutex<Task<AIToolsChangeCommandEnd, Never>?>(nil)
        let wasStopped = Mutex<Bool?>(nil)
        sandbox.onUpdate { sandbox in
            run.withLock { $0?.cancel() }
            wasStopped.withLock { $0 = Task.isCancelled }
            return try sandbox.install()
        }
        let (begin, continuation) = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            for await _ in begin {}
            return await sandbox.provider().perform(plan, operation: UUID()) { _ in }
        }
        run.withLock { $0 = task }
        continuation.finish()

        #expect(await task.value == .done)
        #expect(wasStopped.withLock { $0 } == false)
        #expect(try await sandbox.provider().state(after: plan) == .init(revision: sandbox.source.new))
    }

    @Test func aStopBeforeTheCommandStillStopsTheUpdate() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        let plan = try await sandbox.plan()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await sandbox.provider().perform(plan, operation: UUID()) { _ in }
        }
        #expect(await task.value == .stopped)
        #expect(!sandbox.commands.contains { $0.first == "update" })
    }

    // MARK: - After the change

    @Test(arguments: Sandbox.Source.allCases)
    func oneOfTwoSkillsIsUpdatedAndEverythingElseStays(source: Sandbox.Source) async throws {
        let sandbox = try Sandbox(source)
        defer { sandbox.tearDown() }
        try sandbox.fixture.link(".claude/skills/demo", to: sandbox.url(".agents/skills/demo"))
        try sandbox.writeSkill("demo", below: "work/shop/.agents/skills", greeting: "Of the project")
        try sandbox.fixture.write("{}", to: "work/shop/skills-lock.json")
        let untouched = { sandbox.fixture.fingerprint().filter { $0.key.hasPrefix("work/") || $0.key.contains("skills/other") } }
        let before = untouched()
        let plan = try await sandbox.plan()

        #expect(await sandbox.provider().perform(plan, operation: UUID()) { _ in } == .done)

        #expect(try await sandbox.provider().state(after: plan) == .init(revision: source.new))
        #expect(try await sandbox.provider().state(of: Sandbox.item) == .init(revision: source.new))
        #expect(untouched() == before)
        #expect(!before.isEmpty)
        #expect(sandbox.commands.allSatisfy { $0.contains("-g") && !$0.contains("-p") })
        #expect(!sandbox.requests.flatMap(\.arguments).contains { $0.contains("work/") })
    }

    @Test func aChangeBesideTheSkillIsNotConfirmed() async throws {
        let besides: [@Sendable (Sandbox) throws -> Void] = [
            { try $0.fixture.write("changed", to: ".agents/skills/other/SKILL.md") },
            { try $0.fixture.remove(".agents/skills/other") },
            { try $0.writeLock(["demo": $0.entry(hash: $0.source.new)]) },
            { try $0.writeLock(["demo": $0.entry(hash: $0.source.new), "other": $0.entry(hash: $0.source.new)]) },
            { try $0.fixture.remove(".claude/skills/demo") },
            { try $0.writeSkill("demo", below: ".bob/skills", greeting: "New") },
            { sandbox in
                let other = sandbox.entry(hash: String(repeating: "a", count: 40))
                let moved = sandbox.entry(hash: sandbox.source.new, changing: ["sourceUrl": "https://elsewhere.invalid/one.git"])
                try sandbox.writeLock(["demo": moved, "other": other])
            },
        ]
        for (index, beside) in besides.enumerated() {
            let sandbox = try Sandbox()
            defer { sandbox.tearDown() }
            try sandbox.fixture.link(".claude/skills/demo", to: sandbox.url(".agents/skills/demo"))
            let plan = try await sandbox.plan()
            try sandbox.install()
            #expect(try await sandbox.provider().state(after: plan) == .init(revision: sandbox.source.new))
            try beside(sandbox)
            #expect(try await sandbox.provider().state(after: plan) == nil, "case \(index)")
        }
    }

    @Test func contentAndRecordThatDisagreeAreNotConfirmed() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }
        let plan = try await sandbox.plan()
        // The CLI says it updated the skill, and only its record says so too.
        sandbox.onUpdate { sandbox in
            let answer = try sandbox.install()
            try sandbox.writeSkill("demo", greeting: "Hello")
            return answer
        }

        #expect(await sandbox.provider().perform(plan, operation: UUID()) { _ in } == .done)

        #expect(try await sandbox.provider().state(after: plan) == nil)
        #expect(try await sandbox.provider().state(of: Sandbox.item) == nil)
    }

    @Test(arguments: Sandbox.Source.allCases)
    func aSkillLeftHalfWrittenUnderItsOldRecordIsNotConfirmed(source: Sandbox.Source) async throws {
        let sandbox = try Sandbox(source)
        defer { sandbox.tearDown() }
        let plan = try await sandbox.plan()
        sandbox.onUpdate { sandbox in
            try sandbox.fixture.remove(".agents/skills/demo")
            try sandbox.fixture.write("---\nname: demo\n---\nHello again\n", to: ".agents/skills/demo/SKILL.md")
            throw ProcessRunnerError.cancelled
        }

        #expect(await sandbox.provider().perform(plan, operation: UUID()) { _ in } == .stopped)

        #expect(try await sandbox.provider().state(after: plan) == nil)
        #expect(try await sandbox.provider().state(of: Sandbox.item) == nil)
        guard case .blocked = try await sandbox.finding() else {
            Issue.record("a half-written skill was offered for an update")
            return
        }
    }

    @Test func noPlanTellsTheSourceOrTheAnswer() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.tearDown() }

        let plan = try await sandbox.plan()

        #expect(!String(describing: plan).contains(Sandbox.secret))
        #expect(!String(describing: plan).contains("example.invalid"))
    }
}
