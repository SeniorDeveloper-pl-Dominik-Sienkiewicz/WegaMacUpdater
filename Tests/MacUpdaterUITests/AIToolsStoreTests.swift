import Combine
import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Plugin checks") @MainActor
struct AIToolsStoreTests {
    @Test func startingWegaChecksOnceWithoutAWindowAndGivesTheNumber() async throws {
        let wega = AIToolsStoreFixture()
        defer { wega.tearDown() }
        #expect(!wega.store.isChecking, "creating the store only looks for Claude Code")

        wega.store.start(following: [])

        try #require(wega.reader.started == 1)
        #expect(wega.store.isChecking)
        #expect(wega.store.section == .firstRead)
        let found = Self.result(newer: 2)
        wega.reader.finish(1, with: .result(found))
        await wega.checksEnded()
        #expect(wega.reader.reads == [1: true])
        #expect(!wega.store.isChecking)
        #expect(wega.store.section == .list)
        #expect(wega.store.result == found)
        #expect(wega.store.age == .current)
        #expect(wega.store.newerCount == 2)
        #expect(wega.results.writes == [found])

        for idle in [AIToolsStoreFixture(probe: .nothing)] {
            defer { idle.tearDown() }
            idle.store.start(following: [])
            #expect(idle.reader.started == 0)
            #expect(!idle.store.isChecking)
        }
    }

    @Test func aRestoredResultIsAPreviousOneWithoutANumberUntilACheckSucceeds() async {
        let saved = Self.result(newer: 2)
        let wega = AIToolsStoreFixture(saved: saved)
        defer { wega.tearDown() }

        for moment in ["before the check", "during the check"] {
            #expect(wega.store.result == saved, "\(moment)")
            #expect(wega.store.age == .restored, "\(moment)")
            #expect(wega.store.section == .list, "\(moment)")
            #expect(wega.store.hasList, "\(moment)")
            #expect(wega.store.newerCount == 0, "\(moment)")
            wega.store.sectionOpened()
        }
        #expect(wega.results.writes.isEmpty)

        await wega.check(.failed(.damagedData))
        #expect(wega.store.newerCount == 0)

        let fresh = Self.result(newer: 1)
        await wega.check(.result(fresh))
        #expect(wega.store.result == fresh)
        #expect(wega.store.age == .current)
        #expect(wega.store.newerCount == 1)
    }

    @Test func onlyASignalThatTurnsOnStartsACheckAndNoSignalStartsARefresh() async throws {
        let background = CurrentValueSubject<Bool, Never>(true)
        let window = CurrentValueSubject<Bool, Never>(false)
        let signals = [background.eraseToAnyPublisher(), window.eraseToAnyPublisher()]
        let wega = AIToolsStoreFixture()
        defer { wega.tearDown() }

        wega.store.start(following: signals)
        try #require(wega.reader.started == 1, "a signal that is on already belongs to the start")

        let atStart = wega.store.runningCheck
        window.send(true)
        try #require(wega.reader.started == 2)
        wega.reader.finish(1, with: .result(Self.result(newer: 1)))
        await atStart?.value
        let during = Self.result(newer: 2)
        wega.reader.finish(2, with: .result(during))
        await wega.checksEnded()
        #expect(wega.results.writes == [during], "two starts, one published result")

        background.send(true)
        background.send(false)
        window.send(false)
        #expect(wega.reader.started == 2, "still on and turned off are no starts")

        background.send(true)
        try #require(wega.reader.started == 3)
        let after = Self.result(newer: 3)
        wega.reader.finish(3, with: .result(after))
        await wega.checksEnded()
        #expect(wega.results.writes == [during, after])
        #expect(wega.store.newerCount == 3)

        #expect(wega.refresher.catalogs.isEmpty)
        #expect(wega.store.refreshes.isEmpty)
    }

    @Test func aLateOlderCheckChangesNothing() async throws {
        let newest = Self.result(newer: 2)
        let late: [AIToolsCheckOutcome] = [.result(Self.result(newer: 1)), .failed(.noPermission), .notFound]
        for outcome in late {
            let wega = AIToolsStoreFixture()
            defer { wega.tearDown() }
            wega.store.checkAgain()
            let older = wega.store.runningCheck
            wega.store.checkAgain()
            try #require(wega.reader.started == 2)

            wega.reader.finish(2, with: .result(newest))
            await wega.checksEnded()
            wega.reader.finish(1, with: outcome)
            await older?.value

            #expect(wega.reader.cancelled == [1])
            #expect(wega.store.result == newest, "\(outcome)")
            #expect(wega.store.age == .current, "\(outcome)")
            #expect(wega.store.isClaudeCodeFound, "\(outcome)")
            #expect(wega.results.writes == [newest], "\(outcome)")

            wega.store.checkAgain()
            let replaced = wega.store.runningCheck
            wega.store.checkAgain()
            try #require(wega.reader.started == 4)
            wega.reader.finish(3, with: outcome)
            await replaced?.value
            #expect(wega.store.isChecking, "the newest check still runs: \(outcome)")
            #expect(wega.store.newerCount == 2, "the list and its number stay meanwhile: \(outcome)")
        }
    }

    @Test func aFailedReadKeepsTheResultWithItsCauseAndADefiniteAnswerReplacesIt() async {
        let good = Self.result(newer: 2)
        let empty = AIToolsSamples.result(plugins: [])
        let causes: [(AIToolsCheckFailure, AIToolsStore.Section)] = [(.noPermission, .noPermission), (.damagedData, .damaged)]
        for (cause, screen) in causes {
            let wega = AIToolsStoreFixture()
            defer { wega.tearDown() }

            await wega.check(.failed(cause))
            #expect(wega.store.section == screen, "nothing to keep")
            #expect(wega.results.writes.isEmpty)

            await wega.check(.result(good))
            await wega.check(.failed(cause))
            #expect(wega.store.result == good)
            #expect(wega.store.age == .afterFailure(cause))
            #expect(wega.store.section == .list)
            #expect(wega.store.newerCount == 0)
            #expect(wega.results.writes == [good])

            await wega.check(.result(empty))
            #expect(wega.store.section == .zeroPlugins)
            #expect(wega.store.age == .current)
            #expect(!wega.store.hasList)
            #expect(wega.results.saved == empty)

            await wega.check(.failed(cause))
            #expect(wega.store.section == screen, "a failed read is never shown as zero plugins")

            await wega.check(.result(good))
            await wega.check(.failed(cause))
            await wega.check(.notFound)
            #expect(wega.store.section == .notFound)
            #expect(wega.store.result == nil)
            #expect(wega.store.newerCount == 0)
            #expect(wega.results.saved == nil)

            wega.store.checkAgain()
            #expect(wega.store.section == .firstRead, "the cause went away with the result")
        }
    }

    // MARK: - Private

    /// One plugin that matches its catalog and `count` that are newer there.
    private static func result(newer count: Int) -> AIToolsCheckResult {
        let newer = (0..<count).map { AIToolsSamples.plugin(name: "newer-\($0)", comparison: .newer) }
        return AIToolsSamples.result(plugins: [AIToolsSamples.plugin()] + newer)
    }
}
