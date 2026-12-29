import Combine
import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Plugin checks, their switch and the visible section") @MainActor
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

        for idle in [AIToolsStoreFixture(setting: false), AIToolsStoreFixture(probe: .nothing)] {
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

    @Test func switchingOffDuringACheckEmptiesEverythingAndSwitchingOnChecksAtOnce() async throws {
        let wega = AIToolsStoreFixture()
        defer { wega.tearDown() }
        await wega.check(.result(Self.result(newer: 2)))
        wega.store.checkAgain()
        try #require(wega.reader.started == 2)
        let running = wega.store.runningCheck

        wega.store.setSwitch(false)
        #expect(wega.storedSetting == false)
        for moment in ["at once", "after the dropped check has ended"] {
            #expect(!wega.store.isChecking, "\(moment)")
            #expect(wega.store.section == .off, "\(moment)")
            #expect(wega.store.result == nil, "\(moment)")
            #expect(wega.store.newerCount == 0, "\(moment)")
            #expect(wega.results.saved == nil, "\(moment)")
            wega.reader.finish(2, with: .result(Self.result(newer: 1)))
            await running?.value
        }
        #expect(wega.reader.cancelled == [2])

        wega.store.checkAgain()
        wega.store.sectionOpened()
        try #require(wega.reader.started == 2)

        wega.store.setSwitch(true)
        #expect(wega.storedSetting == true)
        #expect(wega.store.section == .firstRead)
        try #require(wega.reader.started == 3)
        let again = Self.result(newer: 1)
        wega.reader.finish(3, with: .result(again))
        await wega.checksEnded()
        #expect(wega.store.newerCount == 1)
        #expect(wega.results.saved == again)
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
            #expect(!wega.store.isSectionVisible)

            wega.store.checkAgain()
            #expect(wega.store.section == .firstRead, "the cause went away with the result")
        }
    }

    @Test func theSettingAndDetectionDecideChecksSwitchAndVisibility() {
        for situation in Self.situations {
            let wega = AIToolsStoreFixture(setting: situation.stored, probe: situation.probe)
            defer { wega.tearDown() }
            #expect(wega.store.isSwitchOn == situation.isOn, "\(situation)")
            #expect(wega.store.isSectionVisible == situation.isVisible, "known before the first frame: \(situation)")
            #expect(wega.store.isClaudeCodeFound == situation.probe.isFound, "\(situation)")
            #expect(wega.store.isCommandFound == (situation.probe.command != nil), "\(situation)")

            wega.store.start(following: [])

            #expect(wega.reader.started == (situation.checks ? 1 : 0), "\(situation)")
            #expect(wega.store.section == situation.section, "\(situation)")
            #expect(wega.store.setting == situation.stored, "\(situation)")
            #expect(wega.storedSetting == situation.stored, "detection is never written down: \(situation)")
        }
    }

    @Test func claudeCodeThatDisappearsEmptiesResultFileAndNumberWithoutACheck() async {
        let triggers: [(stored: Bool?, look: @MainActor (AIToolsStore) -> Void)] = [
            (nil, { $0.probeAgain() }),
            (true, { $0.checkAgain() }),
            (false, { $0.sectionOpened() }),
        ]
        for (stored, look) in triggers {
            let wega = AIToolsStoreFixture(setting: stored, saved: Self.result(newer: 1))
            defer { wega.tearDown() }
            if stored != false {
                await wega.check(.result(Self.result(newer: 2)))
                #expect(wega.store.newerCount == 2)
            }
            wega.store.checkAgain()
            let running = wega.store.runningCheck
            let started = wega.reader.started

            wega.prober.answer = .nothing
            look(wega.store)
            for moment in ["at once", "after the dropped check has ended"] {
                #expect(!wega.store.isChecking, "\(moment)")
                #expect(wega.store.section == .notFound, "\(moment)")
                #expect(wega.store.result == nil, "\(moment)")
                #expect(wega.store.newerCount == 0, "\(moment)")
                #expect(wega.results.saved == nil, "\(moment)")
                wega.reader.finish(started, with: .result(Self.result(newer: 1)))
                await running?.value
            }
            #expect(wega.store.isSectionVisible == (stored == true))
            #expect(wega.storedSetting == stored)

            wega.prober.answer = .commandAndList
            wega.store.probeAgain()
            #expect(wega.store.isSectionVisible)
            #expect(wega.store.section == (stored == false ? .off : .notFound), "no check runs, so none is announced")
            #expect(wega.reader.started == started)
        }

        let goneBeforeTheStart = AIToolsStoreFixture(probe: .nothing, saved: Self.result(newer: 1))
        defer { goneBeforeTheStart.tearDown() }
        #expect(goneBeforeTheStart.store.result == nil)
        #expect(goneBeforeTheStart.results.saved == nil)
    }

    // MARK: - Private

    private struct Situation {
        let stored: Bool?
        let probe: AIToolsProbe
        let checks: Bool
        let isOn: Bool
        let isVisible: Bool
        let section: AIToolsStore.Section
    }

    private static let situations = [
        Situation(stored: nil, probe: .commandAndList, checks: true, isOn: true, isVisible: true, section: .firstRead),
        Situation(stored: nil, probe: .nothing, checks: false, isOn: false, isVisible: false, section: .notFound),
        Situation(stored: true, probe: .listOnly, checks: true, isOn: true, isVisible: true, section: .firstRead),
        Situation(stored: true, probe: .nothing, checks: false, isOn: true, isVisible: true, section: .notFound),
        Situation(stored: false, probe: .commandAndList, checks: false, isOn: false, isVisible: true, section: .off),
        Situation(stored: false, probe: .nothing, checks: false, isOn: false, isVisible: false, section: .notFound),
    ]

    /// One plugin that matches its catalog and `count` that are newer there.
    private static func result(newer count: Int) -> AIToolsCheckResult {
        let newer = (0..<count).map { AIToolsSamples.plugin(name: "newer-\($0)", comparison: .newer) }
        return AIToolsSamples.result(plugins: [AIToolsSamples.plugin()] + newer)
    }
}
