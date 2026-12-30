import AppKit
import Foundation
import MacUpdaterCore
import SwiftUI
import Synchronization
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("AI Tools: keyboard, VoiceOver, the narrow band and looking off the main actor") @MainActor
struct AIToolsKeyboardTests {
    @Test func aListHasOneTabStopAndTheArrowsStopAtItsEdges() {
        let ids = ["a", "b", "c"]
        #expect(ids.filter { AIToolsRowKeys.isTabStop($0, in: ids, stop: nil) } == ["a"])
        #expect(ids.filter { AIToolsRowKeys.isTabStop($0, in: ids, stop: "b") } == ["b"])
        #expect(ids.filter { AIToolsRowKeys.isTabStop($0, in: ids, stop: "gone") } == ["a"])
        #expect(AIToolsRowKeys.neighbour(of: "b", in: ids, offset: 1) == "c")
        #expect(AIToolsRowKeys.neighbour(of: "b", in: ids, offset: -1) == "a")
        #expect(AIToolsRowKeys.neighbour(of: "a", in: ids, offset: -1) == nil)
        #expect(AIToolsRowKeys.neighbour(of: "c", in: ids, offset: 1) == nil)
    }

    @Test func aRowThatIsNotDrawnLeavesTheTabStopToADrawnOne() {
        let ids = ["a", "b", "c", "d"]
        #expect(AIToolsRowKeys.stop(in: ids, last: "b", drawn: ["a", "b"]) == "b")
        #expect(AIToolsRowKeys.stop(in: ids, last: "a", drawn: ["c", "d"]) == "c")
        #expect(AIToolsRowKeys.stop(in: ids, last: nil, drawn: ["c", "d"]) == "c")
        #expect(AIToolsRowKeys.stop(in: ids, last: "gone", drawn: ["a", "b"]) == "a")
        #expect(AIToolsRowKeys.stop(in: ids, last: "b", drawn: ["another list"]) == "b", "nothing drawn yet")
        #expect(AIToolsRowKeys.stop(in: [String](), last: "b", drawn: ["b"]) == nil)
    }

    @Test func onlyTheEndTheUserWaitsForIsSpokenAndNeverUnderASheet() {
        /// Whether each of three checks in a row is spoken, the first of them `asked` for.
        func spoken(opensEmpty: Bool = false, asked: Bool = false, underSheet: Bool = false) -> [Bool] {
            var end = AIToolsAwaitedEnd(opensEmpty: opensEmpty)
            if asked { end.asked() }
            return [end.isSpoken(underSheet: underSheet), end.isSpoken(underSheet: false), end.isSpoken(underSheet: false)]
        }
        #expect(spoken() == [false, false, false], "checks that started by themselves")
        #expect(spoken(asked: true) == [true, false, false])
        #expect(spoken(asked: true, underSheet: true) == [false, false, false], "nor is it said later")
        #expect(spoken(opensEmpty: true) == [true, false, false], "the first content of a page the user opened")
    }

    @Test func spaceTicksARowThatCanBeTickedAndOtherwiseOpensIt() {
        #expect(AIToolsRowKeys.press(isSpace: true, canTick: true) == .tick)
        #expect(AIToolsRowKeys.press(isSpace: true, canTick: false) == .open)
        #expect(AIToolsRowKeys.press(isSpace: false, canTick: true) == .open)
    }

    @Test func escapeStopsOnlyAChangeThatStoppingLeavesWhole() {
        let harmless = AIToolsChangeSamples.plan(method: .git)
        #expect(AIToolsChangeSheet.escapeStops(harmless, at: nil))
        #expect(!AIToolsChangeSheet.escapeStops(AIToolsChangeSamples.plan(method: .uv), at: nil))
        #expect(!AIToolsChangeSheet.escapeStops(AIToolsChangeSamples.plan(method: .ollama), at: nil))
        let skills = AIToolsChangeSamples.plan(method: .skillsCLI)
        #expect(AIToolsChangeSheet.escapeStops(skills, at: .checking))
        #expect(!AIToolsChangeSheet.escapeStops(skills, at: .changing(nil)))
    }

    @Test func theEndOfACheckAndOfAReadIsSpoken() {
        withLanguage(.pl) {
            let result = AIToolsSamples.result()
            let now = AIToolsSamples.checkedAt
            let band = AIToolsSectionText.summary(result)
            #expect(AIToolsView.announcement(.list, result: result, age: .current, now: now)
                == "Narzędzia AI: \(band)")
            let failed = AIToolsView.announcement(.list, result: result, age: .afterFailure(.damagedData), now: now)
            #expect(failed?.contains("Nie udało się teraz odczytać danych Claude Code") == true)
            #expect(AIToolsView.announcement(.notFound, result: nil, age: .current, now: now)
                == "Narzędzia AI: Nie znalazłam Claude Code")
            #expect(AIToolsView.announcement(.off, result: nil, age: .current, now: now) == nil)
            #expect(AIToolsSourceView.announcement(.models, page: AIToolsSourcePage(summary: "3 modele", groups: []))
                == "Modele: 3 modele")
        }
    }

    @Test func theRefreshButtonSaysWhichCatalogItIsFor() {
        withLanguage(.pl) {
            #expect(AIToolsRefreshButton.spoken(.refresh, catalog: "acme")
                == "\(AIToolsCatalogText.buttonTitle(.refresh)): katalog acme")
        }
    }

    @Test func aBandTooNarrowForItsTextPutsTheTextUnderIt() {
        let width: CGFloat = 980 - 240 - 340 - 2 * WegaLayout.listGutter
        let long = "Poprzedni wynik z 12 grudnia, 14:05 · 12 pluginów Claude Code"
        func height(_ summary: String, at width: CGFloat) -> CGFloat {
            NSHostingView(rootView: AIToolsBandView(
                title: "Narzędzia AI", summary: summary,
                action: ToolMiniBandAction(title: "Sprawdź ponownie", perform: {}), state: .calm, isCollapsed: false
            ).frame(width: width)).fittingSize.height
        }
        #expect(height(long, at: width) > WegaLayout.miniBandHeight)
        #expect(height(long, at: 900) == WegaLayout.miniBandHeight)
    }

    @Test(arguments: [false, true])
    func theBandKeepsItsLayoutWhenACheckStartsAndEnds(isCollapsed: Bool) {
        func height(_ state: ToolMiniBandState, at width: CGFloat) -> CGFloat {
            NSHostingView(rootView: AIToolsBandView(
                title: "Narzędzia AI", summary: "12 pluginów · 3 z nowszą wersją",
                action: ToolMiniBandAction(title: "Sprawdź ponownie", perform: {}), state: state, isCollapsed: isCollapsed
            ).frame(width: width)).fittingSize.height
        }
        let widths = Array(stride(from: CGFloat(320), through: 900, by: 20))
        let calm = widths.map { height(.calm, at: $0) }
        #expect(Set(calm).count > 1, "the widths reach both layouts")
        #expect(calm == widths.map { height(.scanning(progress: nil), at: $0) })
    }

    @Test(.timeLimit(.minutes(1))) func aLookThatDoesNotAnswerKeepsTheLastAnswerAndReportsAChangeLater() async {
        let disk = SlowProber(.commandAndList)
        let (changes, change) = AsyncStream.makeStream(of: Void.self)
        let probe = AIToolsBackgroundProbe(disk) { change.yield() }
        #expect(probe.probe() == .commandAndList, "the first frame gets a real answer")

        disk.hang(thenAnswer: .nothing)
        #expect(probe.probe() == .commandAndList)
        #expect(probe.probe() == .commandAndList)

        disk.release()
        var iterator = changes.makeAsyncIterator()
        await iterator.next()
        #expect(probe.probe() == .nothing)
    }

    @Test func theOtherToolsAreLookedForOffTheMainActor() async {
        let wega = AIToolsStoreFixture(probe: .nothing)
        defer { wega.tearDown() }
        let found = Mutex(true)
        let store = AIToolsSourcesStore(providers: [FakeSlowSource()], plugins: wega.store,
                                        findOtherTool: { found.withLock { $0 } })
        #expect(store.isSectionVisible)

        let ranInATask = Mutex<Bool?>(nil)
        let watched = AIToolsSourcesStore(providers: [FakeSlowSource()], plugins: wega.store) {
            ranInATask.withLock { $0 = withUnsafeCurrentTask { $0 != nil } }
            return true
        }
        await watched.probeAgain()?.value
        #expect(ranInATask.withLock { $0 } == false, "a disk that never answers must not hold a thread of the pool")

        found.withLock { $0 = false }
        let look = store.probeAgain()
        #expect(store.isSectionVisible, "the last answer stands while the disk is asked")
        await look?.value
        #expect(!store.isSectionVisible)
    }
}

/// Answers at once until told to hang; a hung answer waits at most a few seconds, so a caller that
/// waits for it fails instead of stopping the run.
private final class SlowProber: AIToolsProbing {
    private struct State {
        var answer: AIToolsProbe
        var isHanging = false
    }

    private let state: Mutex<State>
    private let gate = DispatchSemaphore(value: 0)

    init(_ answer: AIToolsProbe) { state = Mutex(State(answer: answer)) }

    func hang(thenAnswer answer: AIToolsProbe) { state.withLock { $0 = State(answer: answer, isHanging: true) } }

    func release() {
        state.withLock { $0.isHanging = false }
        gate.signal()
    }

    func probe() -> AIToolsProbe {
        let now = state.withLock { $0 }
        if now.isHanging {
            _ = gate.wait(timeout: .now() + 5)
            gate.signal()
        }
        return now.answer
    }
}

private struct FakeSlowSource: AIToolsSourceProviding {
    let source = AIToolsSource.models

    func read() async -> AIToolsSourceReading {
        AIToolsSourceReading { AIToolsSourcePage(summary: "", groups: []) }
    }
}
