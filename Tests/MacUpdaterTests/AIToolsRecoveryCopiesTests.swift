import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Private copies of skills before a change")
struct AIToolsRecoveryCopiesTests {
    private typealias Bench = AIToolsRecoveryBench

    private func limits(_ total: Int64, free: Int64 = 0) -> AIToolsRecoveryCopies.Limits {
        .init(age: AIToolsRecoveryCopies.Limits.standard.age, totalBytes: total, freeBytes: free)
    }

    private func isBlocked(
        _ block: AIToolsChangeBlock, _ bench: Bench, _ copies: AIToolsRecoveryCopies? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let operation = try await bench.start()
        await #expect(throws: block, sourceLocation: sourceLocation) {
            try await (copies ?? bench.copies()).makeCopy(of: bench.material, for: operation)
        }
        #expect(!bench.names(in: bench.root).contains { $0.hasPrefix(operation.uuidString) }, sourceLocation: sourceLocation)
        try await bench.journal.finish(operation, as: .unchanged, at: bench.now)
    }

    @Test func onlySkillsOfTheSkillsCLIPromiseAWayBack() {
        #expect(AIToolsChangeMethod.allCases.filter { AIToolsRollbackRule(for: $0).allowsUndo } == [.skillsCLI])
        #expect(!AIToolsRollbackRule.plugin.allowsUndo)
        #expect(AIToolsChangeMethod.allCases.filter { AIToolsRollbackRule(for: $0).installsOlderVersion } == [.git, .uv])
    }

    @Test func theOwnersLimitsAreSevenDaysAndTwoHundredMegabytes() {
        #expect(AIToolsRecoveryCopies.Limits.standard.age == 7 * Bench.day)
        #expect(AIToolsRecoveryCopies.Limits.standard.totalBytes == 200_000_000)
    }

    @Test func aCopyHoldsEverythingAndOnlyTheUserCanReadIt() async throws {
        let bench = try Bench()
        let outside = bench.base.appending(path: "outside.txt")
        try Data("private".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(at: bench.folder.appending(path: "out"), withDestinationURL: outside)
        try FileManager.default.createDirectory(at: bench.folder.appending(path: "empty"), withIntermediateDirectories: false)
        let before = try bench.installed()

        let copies = bench.copies()
        let operation = try await bench.start()
        try await copies.makeCopy(of: bench.material, for: operation)

        #expect(try bench.installed() == before)
        let copy = bench.root.appending(path: operation.uuidString)
        #expect(try Bench.contents(of: copy.appending(path: "content")) == [
            "SKILL.md": "600 # First", "scripts": "folder 700", "scripts/run.sh": "600 echo 1",
            "out": "link \(outside.path)", "empty": "folder 700",
        ])
        #expect(try Bench.contents(of: bench.root).values.allSatisfy { ["6", "7", "l", "f"].contains($0.prefix(1)) })
        for place in [bench.root, copy] {
            #expect(try FileManager.default.attributesOfItem(atPath: place.path)[.posixPermissions] as? Int == 0o700)
        }
        let manifest = copy.appending(path: "manifest.json").path
        #expect(try FileManager.default.attributesOfItem(atPath: manifest)[.posixPermissions] as? Int == 0o600)
    }

    @Test func whatCannotBeCopiedWholeIsNotCopied() async throws {
        let bench = try Bench()
        try bench.write("ref", to: "vendor/.git/HEAD")
        try await isBlocked(.noBasis(.unsupportedContent), bench)
        try bench.install(Bench.first)
        #expect(mkfifo(bench.folder.appending(path: "pipe").path, 0o600) == 0)
        try await isBlocked(.noBasis(.unsupportedContent), bench)
        try bench.install(Bench.first)
        try bench.chmod(0, "SKILL.md")
        try await isBlocked(.unreadable, bench)
    }

    @Test func aRecordThatIsNotUnderstoodStopsTheCopy() async throws {
        let bench = try Bench()
        let hash = Bench.hash(of: Bench.first)
        for text in [
            Bench.lockText(hash: hash, version: 4), "[]", "{",
            #"{"version":3,"skills":{"Notes":{},"Notes":{}}}"#,
        ] {
            try Data(text.utf8).write(to: bench.lock)
            try await isBlocked(.recordUnreadable, bench)
        }
        try Data(#"{"version":3,"skills":{}}"#.utf8).write(to: bench.lock)
        try await isBlocked(.noBasis(.noRecord), bench)
    }

    // MARK: - Limits

    @Test func aCopyMayTakeTheWholeLimitButNotOneByteMore() async throws {
        let bench = try Bench()
        let size: Int64 = 13
        try await isBlocked(.copyTooLarge, bench, bench.copies(limits(size - 1)))
        _ = try await bench.finishedCopy(bench.copies(limits(size)))
    }

    @Test func theDiskHasToHoldTheCopyAndTheMargin() async throws {
        let bench = try Bench()
        let copies = bench.copies(limits(1000, free: 100))
        for free in [nil, 112] as [Int64?] {
            bench.freeBytes = free
            try await isBlocked(.noSpaceForCopy, bench, copies)
        }
        bench.freeBytes = 113
        _ = try await bench.finishedCopy(copies)
    }

    @Test func roomIsMadeByTheOldestFinishedCopiesOnly() async throws {
        let bench = try Bench()
        let copies = bench.copies(limits(39))
        let open = try await bench.start(.skill(name: "other", agent: nil))
        try await copies.makeCopy(of: bench.material, for: open)
        var finished: [UUID] = []
        for _ in 0 ..< 2 {
            bench.now += 1
            finished.append(try await bench.finishedCopy(copies))
        }
        #expect(Set(bench.names(in: bench.root)) == Set([open, finished[0], finished[1]].map(\.uuidString)))

        bench.now += 1
        let latest = try await bench.finishedCopy(copies)
        #expect(Set(bench.names(in: bench.root)) == Set([open, finished[1], latest].map(\.uuidString)))

        // Even without any finished copy there would be too little room, so none is given up.
        try bench.write(String(repeating: "x", count: 24), to: "SKILL.md")
        try await isBlocked(.noSpaceForCopy, bench, copies)
        #expect(bench.names(in: bench.root).count == 3)
    }

    @Test func aCopyIsKeptForExactlySevenDays() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let made = bench.now
        let finished = try await bench.finishedCopy(copies)
        let open = try await bench.start()
        try await copies.makeCopy(of: bench.material, for: open)

        bench.now = made + 7 * Bench.day
        await copies.cleanUp(keeping: [])
        #expect(bench.names(in: bench.root).count == 2)
        bench.now += 0.001
        await copies.cleanUp(keeping: [finished])
        #expect(bench.names(in: bench.root).count == 2)
        await copies.cleanUp(keeping: [])
        #expect(bench.names(in: bench.root) == [open.uuidString])
    }

    @Test func theCopyAnOpenUndoWorksWithIsKept() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let first = try await bench.finishedCopy(copies)
        _ = try await bench.start(undoing: first)
        bench.now += 8 * Bench.day
        await copies.cleanUp(keeping: [])
        #expect(bench.names(in: bench.root) == [first.uuidString])
    }

    @Test func aHalfMadeCopyGoesUnlessItsOperationIsOpen() async throws {
        let bench = try Bench()
        let copies = bench.copies()
        let kept = try await bench.finishedCopy(copies)
        let open = UUID()
        for name in ["\(UUID().uuidString).unfinished", "\(open.uuidString).unfinished", UUID().uuidString] {
            try FileManager.default.createDirectory(
                at: bench.root.appending(path: name + "/content"), withIntermediateDirectories: true
            )
        }
        await copies.cleanUp(keeping: [open])
        #expect(Set(bench.names(in: bench.root)) == [kept.uuidString, "\(open.uuidString).unfinished"])
    }
}
