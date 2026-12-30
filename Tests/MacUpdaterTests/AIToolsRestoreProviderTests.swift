import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Taking the update of a skill back")
struct AIToolsRestoreProviderTests {
    private typealias Bench = AIToolsRecoveryBench

    private func provider(
        _ bench: Bench, _ copies: AIToolsRecoveryCopies, exchange: @escaping AIToolsRestoreSwap.Exchange = AIToolsRestoreSwap.system
    ) -> AIToolsRestoreProvider {
        AIToolsRestoreProvider(copies: copies, history: bench.journal, home: bench.home, exchange: exchange)
    }

    private func plan(_ provider: AIToolsRestoreProvider, _ operation: UUID) async throws -> AIToolsChangePlan {
        let finding = try await provider.finding(for: .undo(operation))
        guard case .ready(let plan) = finding else {
            Issue.record("\(finding)")
            throw CancellationError()
        }
        return plan
    }

    private func undo(
        _ operation: UUID, _ bench: Bench, _ copies: AIToolsRecoveryCopies, _ provider: AIToolsRestoreProvider
    ) async throws -> AIToolsChangeEnd {
        let plan = try await plan(provider, operation)
        return await AIToolsChangeExecutor(provider: { _ in provider }, copies: copies, journal: bench.journal)
            .run(plan, consents: []) { _ in }
    }

    private func expectBlock(
        _ block: AIToolsChangeBlock, sourceLocation: SourceLocation = #_sourceLocation,
        after edit: (Bench, UUID) async throws -> Void
    ) async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.update(copies)
        try await edit(bench, operation)
        let provider = provider(bench, copies)
        #expect(try await provider.finding(for: .undo(operation)) == .blocked(block), sourceLocation: sourceLocation)
        #expect(await provider.undoOffers(for: bench.item) == [.init(operation: operation, block: block)], sourceLocation: sourceLocation)
    }

    // MARK: - The way back

    @Test func anUndoBringsBackTheContentAndOnlyTheOwnEntryOfTheLock() async throws {
        let bench = try Bench()
        let link = bench.folder.appending(path: "out")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../../../../outside")
        try bench.chmod(0o640, "SKILL.md")
        let before = try bench.installed()
        let copies = bench.copies()
        let operation = try await bench.update(copies)
        // A client added a neighbour meanwhile, and the user keeps the lock to himself.
        let text = Bench.lockText(hash: Bench.hash(of: Bench.second), neighbour: "7e0")
        try Data(text.utf8).write(to: bench.lock)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: bench.lock.path)

        let provider = provider(bench, copies)
        let plan = try await plan(provider, operation)
        #expect(plan.installed == Bench.state(Bench.second))
        #expect(plan.candidate == Bench.state(Bench.first))
        #expect(plan.recovery == nil)
        #expect(try await provider.state(after: plan) == plan.installed)
        #expect(await provider.undoOffers(for: bench.item) == [.init(operation: operation, block: nil)])

        #expect(try await undo(operation, bench, copies, provider) == .ended(.updated, command: .done))
        var expected = before
        expected["lock"] = Bench.lockText(hash: Bench.hash(of: Bench.first), neighbour: "7e0")
        #expect(try bench.installed() == expected)
        #expect(try FileManager.default.attributesOfItem(atPath: bench.lock.path)[.posixPermissions] as? Int == 0o600)
        #expect(bench.names(in: bench.skills) == ["notes"])
        #expect(bench.names(in: bench.home.appending(path: ".agents")) == [".skill-lock.json", "skills"])

        #expect(bench.names(in: bench.root) == [operation.uuidString])
        #expect(try await provider.finding(for: .undo(operation)) == .nothingToUpdate)
        #expect(await provider.undoOffers(for: bench.item).isEmpty)
    }

    @Test func whatIsInstalledIsToldByTheRecordedHashOnlyWhileTheContentMatchesIt() async throws {
        let bench = try Bench()
        let provider = provider(bench, bench.copies())
        #expect(try await provider.state(of: bench.item) == Bench.state(Bench.first))
        #expect(try await provider.state(of: .skill(name: "notes", agent: .claudeCode)) == nil)
        #expect(try await provider.state(of: .uvTool(name: "notes")) == nil)
        try bench.write("edited", to: "SKILL.md")
        #expect(try await provider.state(of: bench.item) == nil)
    }

    // MARK: - Blocks

    @Test func aLaterEditIsKept() async throws {
        try await expectBlock(.editedLater) { bench, _ in try bench.write("edited", to: "SKILL.md") }
        try await expectBlock(.editedLater) { bench, _ in try bench.chmod(0o755, "new.md") }
        try await expectBlock(.editedLater) { bench, _ in try bench.write("ref", to: ".git/HEAD") }
        try await expectBlock(.editedLater) { bench, _ in
            try Data(Bench.lockText(hash: Bench.hash(of: Bench.first)).utf8).write(to: bench.lock)
        }
        try await expectBlock(.editedLater) { bench, _ in
            try Data(#"{"version":3,"skills":{}}"#.utf8).write(to: bench.lock)
        }
    }

    @Test func aMissingOrDamagedCopyIsNotPutBack() async throws {
        try await expectBlock(.copyGone) { bench, operation in
            try FileManager.default.removeItem(at: bench.root.appending(path: operation.uuidString))
        }
        try await expectBlock(.copyGone) { bench, _ in bench.now += 7 * Bench.day + 1 }
        for name in ["content/SKILL.md", "content/added", "manifest.json", "result.json"] {
            try await expectBlock(.copyDamaged) { bench, operation in
                let file = bench.root.appending(path: "\(operation.uuidString)/\(name)")
                var data = (try? Data(contentsOf: file)) ?? Data()
                data.append(0x20)
                data[data.count / 2] ^= 1
                try data.write(to: file)
            }
        }
        try await expectBlock(.resultUnknown) { bench, operation in
            try FileManager.default.removeItem(at: bench.root.appending(path: "\(operation.uuidString)/result.json"))
        }
    }

    @Test func aRecordOfAnUnknownVersionIsLeftAlone() async throws {
        try await expectBlock(.recordUnreadable) { bench, _ in
            try Data(Bench.lockText(hash: Bench.hash(of: Bench.second), version: 4).utf8).write(to: bench.lock)
        }
    }

    @Test func anotherPlaceOrMissingPermissionsBlock() async throws {
        try await expectBlock(.permissionsChanged) { bench, _ in
            let moved = bench.skills.appending(path: "moved")
            try FileManager.default.moveItem(at: bench.folder, to: moved)
            try FileManager.default.createSymbolicLink(at: bench.folder, withDestinationURL: moved)
        }
        try await expectBlock(.permissionsChanged) { bench, _ in
            try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: bench.lock.path)
        }
        try await expectBlock(.permissionsChanged) { bench, _ in try bench.chmod(0o500, "") }
        try await expectBlock(.permissionsChanged) { bench, operation in
            let file = bench.root.appending(path: "\(operation.uuidString)/manifest.json")
            let manifest = try #require(AIToolsRecoverySealed.decode(AIToolsRecoveryManifest.self, from: Data(contentsOf: file)))
            try AIToolsRecoverySealed.encode(AIToolsRecoveryManifest(
                operation: manifest.operation, createdAt: manifest.createdAt, folder: manifest.folder,
                lockFile: manifest.lockFile, lockKey: manifest.lockKey, folderOwner: manifest.folderOwner + 1,
                lockOwner: manifest.lockOwner, tree: manifest.tree, entry: manifest.entry
            )).write(to: file)
        }
        try await expectBlock(.itemMissing) { bench, _ in try FileManager.default.removeItem(at: bench.folder) }
    }

    @Test func aNewerOperationBlocksUnlessItEndedBeforeAnyChange() async throws {
        for phase in [AIToolsOperationPhase.planned, .copyMade] {
            let bench = try Bench()
            let copies = bench.copies()
            let operation = try await bench.update(copies)
            let halted = try await bench.start()
            try await bench.journal.advance(halted, to: phase)
            #expect(try await provider(bench, copies).finding(for: .undo(operation)) == .blocked(.newerOperation))
            try await bench.journal.finish(halted, as: .unchanged, at: bench.now)
            _ = try await plan(provider(bench, copies), operation)
        }
        for outcome in AIToolsOperationOutcome.allCases where outcome != .updated {
            let bench = try Bench()
            let copies = bench.copies()
            let operation = try await bench.update(copies)
            let newer = try await bench.start()
            try await bench.journal.advance(newer, to: .running)
            try await bench.journal.finish(newer, as: outcome, at: bench.now)
            let provider = provider(bench, copies)
            #expect(try await provider.finding(for: .undo(operation)) == .blocked(.newerOperation))
            #expect(await provider.undoOffers(for: bench.item).first == .init(operation: operation, block: .newerOperation))
        }
    }

    @Test(arguments: [AIToolsOperationOutcome.failed, .unchanged, .unconfirmed, .otherTarget, nil])
    func anUndoThatChangedNothingCanBeTriedAgain(_ outcome: AIToolsOperationOutcome?) async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.update(copies)
        let attempt = try await bench.start(undoing: operation)
        try await bench.journal.advance(attempt, to: .verifying)
        if let outcome { try await bench.journal.finish(attempt, as: outcome, at: bench.now) }

        let isOffered = outcome == .failed || outcome == .unchanged
        let provider = provider(bench, copies)
        let block: AIToolsChangeBlock? = isOffered ? nil : .newerOperation
        #expect(await provider.undoOffers(for: bench.item) == [.init(operation: operation, block: block)])
        guard isOffered else {
            #expect(try await provider.finding(for: .undo(operation)) == .blocked(.newerOperation))
            return
        }
        #expect(try await undo(operation, bench, copies, provider) == .ended(.updated, command: .done))
        #expect(try bench.installed()["SKILL.md"] == "644 # First")
    }

    @Test func aFailedUndoOfAnotherOperationOrALaterEditStillBlocks() async throws {
        try await expectBlock(.newerOperation) { bench, _ in
            let other = try await bench.start(undoing: UUID())
            try await bench.journal.advance(other, to: .verifying)
            try await bench.journal.finish(other, as: .failed, at: bench.now)
        }
        try await expectBlock(.editedLater) { bench, operation in
            let attempt = try await bench.start(undoing: operation)
            try await bench.journal.advance(attempt, to: .verifying)
            try await bench.journal.finish(attempt, as: .failed, at: bench.now)
            try bench.write("edited", to: "SKILL.md")
        }
    }

    @Test func onlyAnUpdateOfASkillThatMayHaveChangedItCanBeTakenBack() async throws {
        let bench = try Bench()
        let provider = provider(bench, bench.copies())
        #expect(try await provider.finding(for: .update(bench.item)) == .blocked(.notSupported))
        #expect(try await provider.finding(for: .undo(UUID())) == .blocked(.copyGone))
        for (item, outcome) in [(bench.item, AIToolsOperationOutcome.unchanged), (bench.item, .failed), (.uvTool(name: "notes"), .updated)] {
            let operation = try await bench.start(item)
            try await bench.journal.finish(operation, as: outcome, at: bench.now)
            #expect(try await provider.finding(for: .undo(operation)) == .blocked(.notSupported))
            #expect(await provider.undoOffers(for: item).isEmpty)
        }
    }

    // MARK: - Failures in the middle

    private enum Trouble: CaseIterable {
        case folderNotExchanged, lockNotExchanged, lockWrittenBefore, lockWrittenDuring, skillEditedDuring
    }

    @Test(arguments: Trouble.allCases)
    private func aFailureInTheMiddleLeavesWhatWasInstalled(_ trouble: Trouble) async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.update(copies)
        let other = Bench.lockText(hash: Bench.hash(of: Bench.second), neighbour: "9")
        let calls = Mutex(0)
        let provider = provider(bench, copies) { first, second in
            let call = calls.withLock { $0 += 1; return $0 }
            switch (trouble, call) {
            case (.folderNotExchanged, 1), (.lockNotExchanged, 2): throw POSIXError(.EIO)
            case (.lockWrittenBefore, 1), (.lockWrittenDuring, 2): try Data(other.utf8).write(to: bench.lock)
            case (.skillEditedDuring, 1): try bench.write("edited", to: "SKILL.md")
            default: break
            }
            try AIToolsRestoreSwap.system(first, second)
        }
        var expected = try bench.installed()
        let end = try await undo(operation, bench, copies, provider)

        switch trouble {
        case .folderNotExchanged, .lockNotExchanged:
            #expect(end == .ended(.failed, command: .failed))
        case .lockWrittenBefore, .lockWrittenDuring:
            expected["lock"] = other
            #expect(end == .ended(.unconfirmed, command: .failed))
        case .skillEditedDuring:
            expected["SKILL.md"] = "644 edited"
            #expect(end == .ended(.unconfirmed, command: .failed))
        }
        #expect(try bench.installed() == expected)
        #expect(bench.names(in: bench.skills) == ["notes"])
        #expect(bench.names(in: bench.home.appending(path: ".agents")) == [".skill-lock.json", "skills"])
        #expect(bench.names(in: bench.root) == [operation.uuidString])
    }

    @Test func aCopyMadeUnusableAfterThePlanChangesNothing() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let operation = try await bench.update(copies)
        let provider = provider(bench, copies)
        let plan = try await plan(provider, operation)
        try bench.write("edited", to: "SKILL.md")
        let before = try bench.installed()
        #expect(await provider.perform(plan, operation: UUID()) { _ in } == .failed)
        #expect(try bench.installed() == before)
    }
}
