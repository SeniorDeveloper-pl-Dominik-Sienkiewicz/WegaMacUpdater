import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

/// The private copy is needed most after an update or an undo that did not go well.
@Suite("Taking a skill back after an update or an undo that broke off")
struct AIToolsRestoreAfterTroubleTests {
    private typealias Bench = AIToolsRecoveryBench

    private func provider(
        _ bench: Bench, _ copies: AIToolsRecoveryCopies, exchange: @escaping AIToolsRestoreSwap.Exchange = AIToolsRestoreSwap.system
    ) -> AIToolsRestoreProvider {
        AIToolsRestoreProvider(copies: copies, history: bench.journal, home: bench.home, exchange: exchange)
    }

    private func undo(
        _ operation: UUID, _ bench: Bench, _ copies: AIToolsRecoveryCopies, exchange: @escaping AIToolsRestoreSwap.Exchange = AIToolsRestoreSwap.system
    ) async throws -> AIToolsChangeEnd {
        let provider = provider(bench, copies, exchange: exchange)
        let finding = try await provider.finding(for: .undo(operation))
        guard case .ready(let plan) = finding else {
            Issue.record("\(finding)")
            throw CancellationError()
        }
        return await AIToolsChangeExecutor(provider: { _ in provider }, copies: copies, journal: bench.journal)
            .run(plan, consents: []) { _ in }
    }

    private func expectCleanUp(_ bench: Bench, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(bench.names(in: bench.skills) == ["notes"], sourceLocation: sourceLocation)
        #expect(bench.names(in: bench.home.appending(path: ".agents")) == [".skill-lock.json", "skills"], sourceLocation: sourceLocation)
    }

    // MARK: - An update that broke off

    enum Leftover: CaseIterable, Sendable {
        case partialFolder, noFolder, newFolderUnderTheOldRecord, noRecord

        fileprivate func leave(on bench: AIToolsRecoveryBench) throws {
            let files = FileManager.default
            switch self {
            case .partialFolder:
                try files.removeItem(at: bench.folder)
                try bench.write("add", to: "new.md")
            case .noFolder:
                try files.removeItem(at: bench.folder)
            case .newFolderUnderTheOldRecord:
                try bench.install(Bench.second)
                try Data(Bench.lockText(hash: Bench.hash(of: Bench.first)).utf8).write(to: bench.lock)
            case .noRecord:
                try files.removeItem(at: bench.folder)
                try Data(#"{"version":3,"skills":{},"other":1}"#.utf8).write(to: bench.lock)
            }
        }
    }

    @Test(arguments: Leftover.allCases, [AIToolsOperationOutcome.unconfirmed, .otherTarget])
    func whateverABrokenUpdateLeftGivesWayToTheCopy(_ leftover: Leftover, _ outcome: AIToolsOperationOutcome) async throws {
        let bench = try Bench()
        let before = try bench.installed()
        let copies = bench.copies()
        let operation = try await bench.unprovedUpdate(copies, as: outcome) { try leftover.leave(on: bench) }

        #expect(await provider(bench, copies).undoOffers(for: bench.item) == [.init(operation: operation, block: nil)])
        guard case .ready(let plan) = try await provider(bench, copies).finding(for: .undo(operation)) else {
            Issue.record("no undo")
            return
        }
        #expect(plan.installed == AIToolsChangeState(), "nobody knows what is there")
        #expect(plan.candidate == Bench.state(Bench.first))

        #expect(try await undo(operation, bench, copies) == .ended(.updated, command: .done))
        var now = try bench.installed()
        if leftover == .noRecord {
            let lock = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: bench.lock)) as? [String: Any])
            #expect(lock["other"] as? Int == 1)
            #expect((lock["skills"] as? [String: Any]).map { Array($0.keys) } == ["Notes"])
            now["lock"] = before["lock"]
        }
        #expect(now == before)
        expectCleanUp(bench)
    }

    @Test(arguments: [Leftover.partialFolder, .noFolder])
    func whatWasEditedAfterABrokenUpdateIsKept(_ leftover: Leftover) async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.unprovedUpdate(copies) { try leftover.leave(on: bench) }
        try bench.write("mine", to: "mine.md")
        #expect(try await provider(bench, copies).finding(for: .undo(operation)) == .blocked(.editedLater))
    }

    @Test(arguments: [Leftover.partialFolder, .noFolder])
    func anUndoOfABrokenUpdateThatFailsLeavesItAndCanBeTriedAgain(_ leftover: Leftover) async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.unprovedUpdate(copies) { try leftover.leave(on: bench) }
        let left = bench.names(in: bench.folder)
        let end = try await undo(operation, bench, copies) { first, second in
            guard !second.hasSuffix(".json") else { throw POSIXError(.EIO) }
            try AIToolsRestoreSwap.system(first, second)
        }
        #expect(end == .ended(.failed, command: .failed))
        #expect(bench.names(in: bench.folder) == left)
        #expect(FileManager.default.fileExists(atPath: bench.folder.path) == (leftover != .noFolder))
        #expect(try await undo(operation, bench, copies) == .ended(.updated, command: .done))
        expectCleanUp(bench)
    }

    @Test func aSkillThatIsGoneIsStillNamedForItsUndo() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        _ = try await bench.unprovedUpdate(copies) { try Leftover.noRecord.leave(on: bench) }
        #expect(await provider(bench, copies).undoableSkills() == [bench.item])
    }

    @Test func anEditMadeBeforeTheResultWasNotedIsNotTakenForTheUpdate() async throws {
        for outcome in [AIToolsOperationOutcome.updated, .otherTarget] {
            let bench = try Bench()
            let copies = bench.copies()
            let operation = try await bench.startedUpdate(copies) { try bench.install(Bench.second) }
            try bench.write("mine", to: "SKILL.md")
            await copies.rememberResult(of: bench.material, for: operation, verified: Bench.state(Bench.second))
            try await bench.journal.finish(operation, as: outcome, at: bench.now)
            #expect(try await provider(bench, copies).finding(for: .undo(operation)) == .blocked(.editedLater))
        }
    }

    // MARK: - An update that ended while Wega was gone

    @Test func aFinishedUpdateGetsItsResultAtTheNextLaunch() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.startedUpdate(copies) { try bench.install(Bench.second) }
        #expect(try await bench.settleAfterRestart(copies).map(\.outcome) == [.updated])
        guard case .ready(let plan) = try await provider(bench, copies).finding(for: .undo(operation)) else {
            Issue.record("the intact copy is not offered")
            return
        }
        #expect(plan.installed == Bench.state(Bench.second))
    }

    @Test func aBrokenUpdateIsOfferedForAnUndoAtTheNextLaunch() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.startedUpdate(copies) { try Leftover.noFolder.leave(on: bench) }
        #expect(try await bench.settleAfterRestart(copies).map(\.outcome) == [.unconfirmed])
        #expect(await provider(bench, copies).undoOffers(for: bench.item) == [.init(operation: operation, block: nil)])
    }

    @Test func aResultNotedBeforeTheCrashIsNotReplacedByALaterEdit() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.startedUpdate(copies) { try bench.install(Bench.second) }
        await copies.rememberResult(of: bench.material, for: operation, verified: Bench.state(Bench.second))
        try bench.write("mine", to: "SKILL.md")
        #expect(try await bench.settleAfterRestart(copies).map(\.outcome) == [.unconfirmed])
        #expect(try await provider(bench, copies).finding(for: .undo(operation)) == .blocked(.editedLater))
    }

    // MARK: - Leftovers of an earlier try

    @Test func whatAnInterruptedPreparationLeftDoesNotStopTheNextTry() async throws {
        let ready = Bench.lockText(hash: Bench.hash(of: Bench.first))
        let locks = ["", String(ready.prefix(40)), ready, Bench.lockText(hash: Bench.hash(of: Bench.first), neighbour: "7")]
        let contents: [[String: String]?] = [nil, [:], ["SKILL.md": "# Fi"], ["SKILL.md": "# First"], Bench.first]
        for (index, files) in contents.enumerated() {
            let bench = try Bench()
            let copies = bench.copies()
            let operation = try await bench.update(copies)
            try makeStaging(bench, operation, files)
            if index < locks.count { try Data(locks[index].utf8).write(to: bench.readyLock(operation)) }

            #expect(try await undo(operation, bench, copies) == .ended(.updated, command: .done), "case \(index)")
            #expect(try bench.installed()["SKILL.md"] == "644 # First")
            expectCleanUp(bench)
        }
    }

    @Test func aLeftoverThatMayBelongToAnotherIsNeverDeleted() async throws {
        let foreign = Bench.lockText(hash: Bench.hash(of: Bench.second), neighbour: "99")
        for isLock in [true, false] {
            let bench = try Bench()
            let copies = bench.copies()
            let operation = try await bench.update(copies)
            if isLock {
                try Data(foreign.utf8).write(to: bench.readyLock(operation))
            } else {
                try makeStaging(bench, operation, ["SKILL.md": "# First", "mine.md": "mine"])
            }
            let before = try bench.installed()

            #expect(try await undo(operation, bench, copies) == .ended(.failed, command: .failed))
            #expect(try bench.installed() == before)
            bench.now += 8 * Bench.day
            await copies.cleanUp(keeping: [])
            #expect(bench.names(in: bench.root).isEmpty)
            if isLock {
                #expect(try String(contentsOf: bench.readyLock(operation), encoding: .utf8) == foreign)
            } else {
                #expect(FileManager.default.fileExists(atPath: bench.staging(operation).appending(path: "content/mine.md").path))
            }
        }
    }

    private func makeStaging(_ bench: Bench, _ operation: UUID, _ files: [String: String]?) throws {
        let staging = bench.staging(operation)
        try FileManager.default.createDirectory(
            at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        guard let files else { return }
        let content = staging.appending(path: "content")
        try FileManager.default.createDirectory(at: content, withIntermediateDirectories: false)
        for (path, text) in files {
            let file = content.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
            if path.hasSuffix(".sh") { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path) }
        }
    }

    // MARK: - An undo that Wega did not live to end

    /// An open undo whose folder already changed places, with the lock still as after the update.
    private func halfDoneUndo(_ bench: Bench, _ copies: AIToolsRecoveryCopies, neighbour: String = "1.50") async throws -> UUID {
        let operation = try await bench.update(copies)
        let attempt = try await bench.start(undoing: operation)
        try await bench.journal.advance(attempt, to: .running)
        let staging = bench.staging(operation)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try FileManager.default.moveItem(at: bench.folder, to: staging.appending(path: "content"))
        try bench.install(Bench.first)
        try Data(Bench.lockText(hash: Bench.hash(of: Bench.second), neighbour: neighbour).utf8).write(to: bench.lock)
        try Data(Bench.lockText(hash: Bench.hash(of: Bench.first)).utf8).write(to: bench.readyLock(operation))
        return operation
    }

    @Test func anUndoCutBetweenItsTwoStepsIsFinishedAtTheNextLaunch() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        _ = try await halfDoneUndo(bench, copies, neighbour: "7e0")

        let records = try await bench.settleAfterRestart(copies)

        #expect(records.map(\.outcome) == [.updated, .updated])
        #expect(records.first?.phase == .undone)
        let now = try bench.installed()
        #expect(now["SKILL.md"] == "644 # First")
        #expect(now["lock"] == Bench.lockText(hash: Bench.hash(of: Bench.first), neighbour: "7e0"))
        expectCleanUp(bench)
    }

    @Test func anUndoIntoAMissingFolderCutBetweenItsTwoStepsIsFinishedToo() async throws {
        let bench = try Bench()
        let before = try bench.installed()
        let copies = bench.copies()
        let operation = try await bench.unprovedUpdate(copies) {
            try Leftover.noFolder.leave(on: bench)
            try Data(Bench.lockText(hash: Bench.hash(of: Bench.second)).utf8).write(to: bench.lock)
        }
        guard case .ready(let plan) = try await provider(bench, copies).finding(for: .undo(operation)) else {
            Issue.record("no undo")
            return
        }
        try await bench.journal.advance(try await bench.journal.start(plan, at: bench.now), to: .running)
        try makeStaging(bench, operation, nil)
        try bench.install(Bench.first)
        try Data(Bench.lockText(hash: Bench.hash(of: Bench.second)).utf8).write(to: bench.lock)

        #expect(try await bench.settleAfterRestart(copies).map(\.outcome) == [.unconfirmed, .updated])
        #expect(try bench.installed() == before)
        expectCleanUp(bench)
    }

    @Test func anEditCaughtInACutUndoComesBack() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await halfDoneUndo(bench, copies)
        try Data("mine".utf8).write(to: bench.staging(operation).appending(path: "content/mine.md"))

        let records = try await bench.settleAfterRestart(copies)

        #expect(records.map(\.outcome) == [.updated, .unconfirmed])
        #expect(records.first?.phase != .undone)
        let now = try bench.installed()
        #expect(now["mine.md"] == "644 mine")
        #expect(now["SKILL.md"] == "644 # Second")
        #expect(now["lock"] == Bench.lockText(hash: Bench.hash(of: Bench.second)))
    }

    @Test func aRecordChangedByAnotherProgramAfterACutUndoIsLeftAlone() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await halfDoneUndo(bench, copies)
        try Data(Bench.lockText(hash: String(repeating: "c", count: 64)).utf8).write(to: bench.lock)
        let before = try bench.installed()

        #expect(try await bench.settleAfterRestart(copies).map(\.outcome) == [.updated, .unconfirmed])
        #expect(try bench.installed() == before)
        #expect(FileManager.default.fileExists(atPath: bench.staging(operation).appending(path: "content/new.md").path))
    }

    @Test func anUndoCutBeforeItsFirstStepChangedNothingAndIsStillOffered() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.update(copies)
        let attempt = try await bench.start(undoing: operation)
        try await bench.journal.advance(attempt, to: .running)
        try makeStaging(bench, operation, Bench.first)

        #expect(try await bench.settleAfterRestart(copies).map(\.outcome) == [.updated, .unchanged])
        #expect(await provider(bench, copies).undoOffers(for: bench.item) == [.init(operation: operation, block: nil)])
    }

    @Test func anUndoCutAfterItsLastStepIsDoneAndTidiedUp() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await halfDoneUndo(bench, copies)
        try FileManager.default.removeItem(at: bench.readyLock(operation))
        try FileManager.default.moveItem(at: bench.lock, to: bench.readyLock(operation))
        try Data(Bench.lockText(hash: Bench.hash(of: Bench.first)).utf8).write(to: bench.lock)

        let records = try await bench.settleAfterRestart(copies)
        #expect(records.map(\.outcome) == [.updated, .updated])
        #expect(records.first?.phase == .undone)
        expectCleanUp(bench)
    }
}
