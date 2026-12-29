import Combine
import Foundation
import MacUpdaterCore
import Synchronization
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Refreshing one catalog of Claude Code") @MainActor
struct AIToolsStoreRefreshTests {
    @Test func onlyAConfirmedRefreshStartsTheCommand() async throws {
        let signal = CurrentValueSubject<Bool, Never>(false)
        let wega = try await RefreshFixture.withCurrentResult()
        defer { wega.tearDown() }
        let triggers: [(name: String, pull: @MainActor () -> Void)] = [
            ("the start of Wega", { wega.store.start(following: [signal.eraseToAnyPublisher()]) }),
            ("an app check", { signal.send(true) }),
            ("opening the section", { wega.store.sectionOpened() }),
            ("„Sprawdź ponownie”", { wega.store.checkAgain() }),
            ("the switch", { wega.store.setSwitch(true) }),
        ]
        for (number, trigger) in zip(2..., triggers) {
            trigger.pull()
            #expect(wega.store.refreshes.isEmpty, "\(trigger.name)")
            try await wega.endCheck(number, with: .result(Self.found))
            #expect(wega.store.refreshes.isEmpty, "\(trigger.name)")
            try #require(wega.store.refreshTask == nil, "\(trigger.name)")
        }

        let refresh = try await wega.beginRefresh(Self.catalog)
        wega.command.finish(1, with: .ended(.done))
        await refresh.value
        try await wega.endCheck(7, with: .result(Self.found))
        #expect(wega.command.begun == [Self.catalog])
    }

    @Test func aSecondCatalogIsRefusedUntilTheFirstShowsItsOutcome() async throws {
        let wega = try await RefreshFixture.withCurrentResult()
        defer { wega.tearDown() }
        let refresh = try await wega.beginRefresh(Self.catalog)

        wega.store.refreshCatalog(Self.other)
        #expect(wega.store.refreshes == [Self.catalog: .running])
        try await wega.endCheck(2, with: .result(Self.found))
        #expect(wega.store.refreshes == [Self.catalog: .running], "that check does not follow the refresh")

        wega.command.finish(1, with: .ended(.done))
        await refresh.value
        wega.store.refreshCatalog(Self.other)
        #expect(wega.store.refreshes == [Self.catalog: .running], "the files are still being read again")
        try await wega.endCheck(4, with: .result(Self.found))
        #expect(wega.store.refreshes == [Self.catalog: .ended(.done)])
        #expect(wega.command.begun == [Self.catalog])

        try await wega.refresh(Self.other, endingWith: .ended(.done))
        #expect(wega.command.begun == [Self.catalog, Self.other])
        #expect(wega.store.refreshes == [Self.catalog: .ended(.done), Self.other: .ended(.done)])
    }

    @Test func anOutcomeWaitsForTheCheckThatFollowsAndLeavesTheResultCurrent() async throws {
        for outcome in AIToolsRefreshOutcome.allCases where outcome != .stopped {
            let wega = try await RefreshFixture.withCurrentResult()
            defer { wega.tearDown() }
            let refresh = try await wega.beginRefresh(Self.catalog)
            wega.command.finish(1, with: .ended(outcome))
            await refresh.value
            #expect(wega.store.refreshes == [Self.catalog: .running], "the old date still stands there: \(outcome)")
            #expect(wega.store.result == Self.found, "\(outcome)")
            #expect(wega.store.age == .current, "\(outcome)")
            #expect(wega.store.newerCount == 2, "\(outcome)")

            try await wega.endCheck(2, with: .result(Self.readAgain))
            #expect(wega.store.refreshes == [Self.catalog: .ended(outcome)])
            #expect(wega.store.result == Self.readAgain, "\(outcome)")
            #expect(wega.store.age == .current, "\(outcome)")
        }

        let overtaken = try await RefreshFixture.withCurrentResult()
        defer { overtaken.tearDown() }
        let refresh = try await overtaken.beginRefresh(Self.catalog)
        overtaken.command.finish(1, with: .ended(.done))
        await refresh.value
        let replaced = try #require(overtaken.store.runningCheck)
        overtaken.store.checkAgain()
        overtaken.reader.finish(2, with: .result(Self.found))
        await replaced.value
        #expect(overtaken.store.refreshes == [Self.catalog: .running], "the newer check brings the date")
        try await overtaken.endCheck(3, with: .result(Self.readAgain))
        #expect(overtaken.store.refreshes == [Self.catalog: .ended(.done)])

        // Claude Code disappears while the command runs, and while the files are read again.
        for commandRuns in [true, false] {
            let gone = try await RefreshFixture.withCurrentResult()
            defer { gone.tearDown() }
            let refresh = try await gone.beginRefresh(Self.catalog)
            if commandRuns {
                gone.prober.answer = .nothing
                gone.store.probeAgain()
                #expect(gone.store.refreshes == [Self.catalog: .running], "the confirmed command runs on")
            }
            gone.command.finish(1, with: .ended(.unreachable))
            await refresh.value
            gone.prober.answer = .nothing
            gone.store.probeAgain()
            #expect(!gone.store.isChecking)
            #expect(gone.store.refreshes == [Self.catalog: .ended(.unreachable)], "no check is left to wait for")
        }
    }

    @Test func stoppingFreesTheRowAtOnceAndTheNextRefreshWaitsForTheStoppedCommand() async throws {
        // The command may also have answered just before it was stopped.
        let crossings: [(next: String, lateEnd: AIToolsRefreshEnd)] = [
            (Self.other, .ended(.stopped)), (Self.catalog, .ended(.unreachable)),
        ]
        for (next, lateEnd) in crossings {
            let wega = try await RefreshFixture.withCurrentResult()
            defer { wega.tearDown() }
            let stopped = try await wega.beginRefresh(Self.catalog)
            wega.store.stopRefresh()
            #expect(wega.store.refreshes.isEmpty)
            #expect(wega.reader.started == 1, "the command may still write")

            wega.store.refreshCatalog(next)
            let waiting = try #require(wega.store.refreshTask)
            await Self.letOtherWorkRun()
            #expect(wega.store.refreshes == [next: .running])
            #expect(wega.command.begun == [Self.catalog])

            wega.command.finish(1, with: lateEnd)
            await stopped.value
            #expect(wega.command.cancelled == [1])
            try await wega.endCheck(2, with: .result(Self.found))
            #expect(wega.store.refreshes == [next: .running], "the row belongs to the next refresh")

            #expect(await wega.command.nextBeginning() == next)
            wega.command.finish(2, with: .ended(.done))
            await waiting.value
            try await wega.endCheck(3, with: .result(Self.found))
            #expect(wega.store.refreshes == [next: .ended(.done)])
        }

        let wega = try await RefreshFixture.withCurrentResult()
        defer { wega.tearDown() }
        _ = try await wega.beginRefresh(Self.catalog)
        wega.store.stopRefresh()
        wega.store.refreshCatalog(Self.other)
        let waiting = try #require(wega.store.refreshTask)
        wega.store.stopRefresh()
        #expect(wega.store.refreshes.isEmpty)
        wega.command.finish(1, with: .ended(.stopped))
        wega.command.finish(2, with: .ended(.done))
        await waiting.value
        #expect(wega.command.begun == [Self.catalog], "stopped before its turn")
        try await wega.endCheck(wega.reader.started, with: .result(Self.found))
        #expect(wega.store.refreshes.isEmpty)

        let readingAgain = try await RefreshFixture.withCurrentResult()
        defer { readingAgain.tearDown() }
        let refresh = try await readingAgain.beginRefresh(Self.catalog)
        readingAgain.command.finish(1, with: .ended(.unreachable))
        await refresh.value
        readingAgain.store.stopRefresh()
        #expect(readingAgain.store.refreshes.isEmpty)
        readingAgain.store.refreshCatalog(Self.other)
        try await readingAgain.endCheck(2, with: .result(Self.found))
        #expect(readingAgain.store.refreshes == [Self.other: .running], "the outcome that was stopped is nobody's")
    }

    @Test func switchingOffStopsTheRefreshAndDropsWhateverEndsLater() async throws {
        let wega = try await RefreshFixture.withCurrentResult()
        defer { wega.tearDown() }
        try await wega.refresh(Self.other, endingWith: .ended(.unreachable))
        let running = try await wega.beginRefresh(Self.catalog)
        wega.store.setSwitch(false)
        #expect(wega.store.refreshes.isEmpty, "the earlier outcome goes too")
        wega.command.finish(2, with: .ended(.unreachable))
        await running.value
        #expect(wega.command.cancelled == [2])
        wega.store.refreshCatalog(Self.catalog)
        #expect(wega.store.refreshes.isEmpty)
        #expect(wega.reader.started == 2, "switched off, nothing is checked")

        let onAgain = try await RefreshFixture.withCurrentResult()
        defer { onAgain.tearDown() }
        let dropped = try await onAgain.beginRefresh(Self.catalog)
        onAgain.store.setSwitch(false)
        onAgain.store.setSwitch(true)
        try await onAgain.endCheck(2, with: .result(Self.found))
        onAgain.store.refreshCatalog(Self.other)
        let next = try #require(onAgain.store.refreshTask)
        await Self.letOtherWorkRun()
        #expect(onAgain.command.begun == [Self.catalog], "the dropped command is still ending")
        onAgain.command.finish(1, with: .ended(.unreachable))
        await dropped.value
        #expect(onAgain.reader.started == 2, "it was dropped, also when the switch is on again")
        #expect(onAgain.store.refreshes == [Self.other: .running])
        onAgain.command.finish(2, with: .ended(.done))
        await next.value
        try await onAgain.endCheck(3, with: .result(Self.found))
        #expect(onAgain.store.refreshes == [Self.other: .ended(.done)])

        let offWhileWaiting = try await RefreshFixture.withCurrentResult()
        defer { offWhileWaiting.tearDown() }
        _ = try await offWhileWaiting.beginRefresh(Self.catalog)
        offWhileWaiting.store.stopRefresh()
        offWhileWaiting.store.refreshCatalog(Self.other)
        let waiting = try #require(offWhileWaiting.store.refreshTask)
        offWhileWaiting.store.setSwitch(false)
        offWhileWaiting.command.finish(1, with: .ended(.stopped))
        offWhileWaiting.command.finish(2, with: .ended(.done))
        await waiting.value
        #expect(offWhileWaiting.command.begun == [Self.catalog])
        #expect(offWhileWaiting.reader.started == 1)
        #expect(offWhileWaiting.store.refreshes.isEmpty)

        let offWhileReading = try await RefreshFixture.withCurrentResult()
        defer { offWhileReading.tearDown() }
        let ended = try await offWhileReading.beginRefresh(Self.catalog)
        offWhileReading.command.finish(1, with: .ended(.unreachable))
        await ended.value
        let check = try #require(offWhileReading.store.runningCheck)
        offWhileReading.store.setSwitch(false)
        offWhileReading.reader.finish(2, with: .result(Self.found))
        await check.value
        #expect(offWhileReading.store.refreshes.isEmpty)
    }

    @Test func aRefreshThatWasNotStartedClosesWithoutATextAndIsFollowedByACheck() async throws {
        for end in [AIToolsRefreshEnd.notStarted, .ended(.stopped)] {
            let wega = try await RefreshFixture.withCurrentResult()
            defer { wega.tearDown() }
            let refresh = try await wega.beginRefresh(Self.catalog)
            wega.command.finish(1, with: end)
            await refresh.value
            try await wega.endCheck(2, with: .result(Self.readAgain))
            #expect(wega.store.refreshes.isEmpty, "\(end)")
            #expect(wega.store.result == Self.readAgain, "\(end)")
        }
    }

    @Test func overAPreviousResultNothingStartsAndACheckRuns() async throws {
        let withoutResult = RefreshFixture()
        let restored = RefreshFixture(saved: Self.found)
        let afterFailure = try await RefreshFixture.withCurrentResult()
        afterFailure.store.checkAgain()
        try await afterFailure.endCheck(2, with: .failed(.noPermission))
        for (wega, nextCheck) in [(withoutResult, 1), (restored, 1), (afterFailure, 3)] {
            defer { wega.tearDown() }
            wega.store.refreshCatalog(Self.catalog)
            #expect(wega.store.refreshes.isEmpty)
            #expect(wega.store.refreshTask == nil)
            try await wega.endCheck(nextCheck, with: .result(Self.found))
            #expect(wega.command.begun.isEmpty)
        }

        let turnedOld = try await RefreshFixture.withCurrentResult()
        defer { turnedOld.tearDown() }
        _ = try await turnedOld.beginRefresh(Self.catalog)
        turnedOld.store.stopRefresh()
        turnedOld.store.refreshCatalog(Self.other)
        let waiting = try #require(turnedOld.store.refreshTask)
        turnedOld.store.checkAgain()
        try await turnedOld.endCheck(2, with: .failed(.damagedData))
        turnedOld.command.finish(1, with: .ended(.stopped))
        turnedOld.command.finish(2, with: .ended(.done))
        await waiting.value
        #expect(turnedOld.command.begun == [Self.catalog], "the result turned old before its turn")
        try await turnedOld.endCheck(turnedOld.reader.started, with: .result(Self.found))
        #expect(turnedOld.store.refreshes.isEmpty)
    }

    @Test func anOutcomeStaysAtItsCatalogUntilTheNextRefreshOfThatCatalog() async throws {
        let wega = try await RefreshFixture.withCurrentResult()
        defer { wega.tearDown() }
        let outcome = [Self.catalog: AIToolsRefreshState.ended(.unreachable)]
        try await wega.refresh(Self.catalog, endingWith: .ended(.unreachable))
        #expect(wega.store.refreshes == outcome)

        wega.store.checkAgain()
        try await wega.endCheck(3, with: .failed(.noPermission))
        #expect(wega.store.refreshes == outcome, "after a failed check")
        wega.store.refreshCatalog(Self.catalog)
        try await wega.endCheck(4, with: .result(Self.found))
        #expect(wega.store.refreshes == outcome, "after a refresh that was refused")
        wega.prober.answer = .nothing
        wega.store.checkAgain()
        wega.prober.answer = .commandAndList
        wega.store.checkAgain()
        try await wega.endCheck(5, with: .result(Self.found))
        #expect(wega.store.refreshes == outcome, "after Claude Code was gone for a while")

        try await wega.refresh(Self.other, endingWith: .ended(.done))
        #expect(wega.store.refreshes == outcome.merging([Self.other: .ended(.done)]) { $1 })

        _ = try await wega.beginRefresh(Self.catalog)
        #expect(wega.store.refreshes == [Self.catalog: .running, Self.other: .ended(.done)])
        wega.store.stopRefresh()
        #expect(wega.store.refreshes == [Self.other: .ended(.done)])
    }

    // MARK: - Private

    private static let catalog = "sample-tools"
    private static let other = "other-tools"

    /// What the first check of every fixture finds, with two newer plugins.
    fileprivate static let found = AIToolsSamples.result(plugins: [
        AIToolsSamples.plugin(name: "newer-1", comparison: .newer),
        AIToolsSamples.plugin(name: "newer-2", comparison: .newer),
    ])

    /// The same plugins, read after a refresh.
    private static let readAgain = AIToolsSamples.result(
        checkedAt: AIToolsSamples.checkedAt.addingTimeInterval(300), plugins: found.plugins)

    /// Gives work that must not have started the chance to start. Correct code passes however
    /// little this runs; it can only miss a mistake.
    private static func letOtherWorkRun() async {
        for _ in 0..<200 { await Task.yield() }
    }
}

/// The refresher of the other store tests, which also tells when a command has begun.
private final class FakeCatalogCommand: AIToolsRefreshing {
    private let ends = FakeAIToolsRefresher()
    private let names = Mutex<[String]>([])
    private let beginnings = AsyncStream<String>.makeStream()

    /// The catalog of every command that has begun.
    var begun: [String] { names.withLock { $0 } }

    var cancelled: Set<Int> { ends.cancelled }

    func finish(_ number: Int, with end: AIToolsRefreshEnd) { ends.finish(number, with: end) }

    /// Waits for the next command that begins, or takes one that has begun since the last call.
    func nextBeginning() async -> String? { await beginnings.stream.first { _ in true } }

    func refresh(catalog: String) async -> AIToolsRefreshEnd {
        names.withLock { $0.append(catalog) }
        beginnings.continuation.yield(catalog)
        return await ends.refresh(catalog: catalog)
    }
}

/// A store whose checks and commands end when the test says so.
@MainActor
private final class RefreshFixture {
    let reader = FakeAIToolsReader()
    let command = FakeCatalogCommand()
    let prober = FakeAIToolsProber(.commandAndList)
    let store: AIToolsStore
    let tearDown: () -> Void

    init(saved: AIToolsCheckResult? = nil) {
        let defaults: UserDefaults
        (defaults, tearDown) = TestDefaults.isolated("ai-tools-refresh")
        store = AIToolsStore(
            reader: reader,
            refresher: command,
            results: FakeAIToolsResults(saved: saved),
            prober: prober,
            defaults: defaults,
            now: { [reader] in reader.now() }
        )
    }

    /// The only state a refresh may start from. It takes check number 1.
    static func withCurrentResult() async throws -> RefreshFixture {
        let fixture = RefreshFixture()
        fixture.store.checkAgain()
        try await fixture.endCheck(1, with: .result(AIToolsStoreRefreshTests.found))
        return fixture
    }

    /// Ends the running check, which must be the one with this number: the count is compared before
    /// anything is awaited, so a missing or a needless check fails the test instead of hanging it.
    func endCheck(
        _ number: Int, with outcome: AIToolsCheckOutcome, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        try #require(reader.started == number, sourceLocation: sourceLocation)
        let check = try #require(store.runningCheck, sourceLocation: sourceLocation)
        reader.finish(number, with: outcome)
        await check.value
    }

    /// Confirms a refresh and waits until its command runs.
    func beginRefresh(
        _ catalog: String, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> Task<Void, Never> {
        store.refreshCatalog(catalog)
        try #require(store.refreshes[catalog] == .running, sourceLocation: sourceLocation)
        let refresh = try #require(store.refreshTask, sourceLocation: sourceLocation)
        #expect(await command.nextBeginning() == catalog, sourceLocation: sourceLocation)
        return refresh
    }

    /// A whole refresh with the check that follows it.
    func refresh(_ catalog: String, endingWith end: AIToolsRefreshEnd) async throws {
        let number = command.begun.count + 1
        let refresh = try await beginRefresh(catalog)
        command.finish(number, with: end)
        await refresh.value
        try await endCheck(reader.started, with: .result(AIToolsStoreRefreshTests.found))
    }
}
