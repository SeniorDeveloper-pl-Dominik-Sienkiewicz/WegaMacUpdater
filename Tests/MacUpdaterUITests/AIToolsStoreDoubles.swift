import Foundation
import MacUpdaterCore
import Synchronization
import WegaTestSupport
@testable import WegaMacUpdater

/// Hands a value to whoever waits for its number, whichever of the two comes first. A cancellation
/// is noted but does not end the wait: the test decides when cancelled work really stops.
private final class Answers<Value: Sendable>: Sendable {
    private struct State {
        var given: [Int: Value] = [:]
        var waiting: [Int: CheckedContinuation<Value, Never>] = [:]
        var cancelled: Set<Int> = []
    }

    private let state = Mutex(State())

    var cancelled: Set<Int> { state.withLock { $0.cancelled } }

    func give(_ value: Value, to number: Int) {
        let waiting = state.withLock { state -> CheckedContinuation<Value, Never>? in
            if let waiting = state.waiting.removeValue(forKey: number) { return waiting }
            state.given[number] = value
            return nil
        }
        waiting?.resume(returning: value)
    }

    func value(for number: Int) async -> Value {
        let value = await withCheckedContinuation { continuation in
            let given = state.withLock { state -> Value? in
                if let given = state.given.removeValue(forKey: number) { return given }
                state.waiting[number] = continuation
                return nil
            }
            if let given { continuation.resume(returning: given) }
        }
        if Task.isCancelled {
            state.withLock { _ = $0.cancelled.insert(number) }
        }
        return value
    }
}

/// Reads nothing and answers when the test says so, also before the read has begun.
///
/// Checks are numbered from 1 in the order the store starts them. The number travels as the time
/// of the check, because two reads that wait at once may begin in any order; so the store under
/// test takes its time from `now()`.
final class FakeAIToolsReader: AIToolsReading {
    private struct State {
        var times: [Date] = []
        var reads: [Int: Bool] = [:]
    }

    private let state = Mutex(State())
    private let answers = Answers<AIToolsCheckOutcome>()

    /// How many checks the store has started, whether or not their reads have begun.
    var started: Int { state.withLock { $0.times.count } }

    /// The checks whose read has begun, each with whether the store had found the command.
    var reads: [Int: Bool] { state.withLock { $0.reads } }

    /// The checks that had been cancelled by the time they ended.
    var cancelled: Set<Int> { answers.cancelled }

    /// The store's clock: every check gets a time of its own, a minute after the one before.
    func now() -> Date {
        state.withLock { state in
            let time = AIToolsSamples.checkedAt.addingTimeInterval(60 * Double(state.times.count))
            state.times.append(time)
            return time
        }
    }

    func finish(_ number: Int, with outcome: AIToolsCheckOutcome) {
        answers.give(outcome, to: number)
    }

    func check(commandFound: Bool, at time: Date) async throws -> AIToolsCheckOutcome {
        let number = state.withLock { state in
            let number = (state.times.firstIndex(of: time) ?? 0) + 1
            state.reads[number] = commandFound
            return number
        }
        return await answers.value(for: number)
    }
}

/// Starts no command and ends when the test says so. Refreshes are numbered from 1 in the order
/// they begin.
final class FakeAIToolsRefresher: AIToolsRefreshing {
    private let begun = Mutex<[String]>([])
    private let answers = Answers<AIToolsRefreshEnd>()

    /// The catalog of every refresh that has begun.
    var catalogs: [String] { begun.withLock { $0 } }

    /// The refreshes that had been cancelled by the time they ended.
    var cancelled: Set<Int> { answers.cancelled }

    func finish(_ number: Int, with end: AIToolsRefreshEnd) {
        answers.give(end, to: number)
    }

    func refresh(catalog: String) async -> AIToolsRefreshEnd {
        let number = begun.withLock { begun in
            begun.append(catalog)
            return begun.count
        }
        return await answers.value(for: number)
    }
}

/// Keeps the saved result in memory, with every write in its order.
final class FakeAIToolsResults: AIToolsResultStoring {
    private(set) var saved: AIToolsCheckResult?
    private(set) var writes: [AIToolsCheckResult?] = []

    init(saved: AIToolsCheckResult? = nil) {
        self.saved = saved
    }

    func load() -> AIToolsCheckResult? { saved }

    func save(_ result: AIToolsCheckResult?) {
        saved = result
        writes.append(result)
    }
}

/// Finds what the test last put into `answer`.
final class FakeAIToolsProber: AIToolsProbing {
    private let current: Mutex<AIToolsProbe>

    init(_ answer: AIToolsProbe) {
        current = Mutex(answer)
    }

    var answer: AIToolsProbe {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }

    func probe() -> AIToolsProbe { answer }
}

extension AIToolsProbe {
    static let commandAndList = AIToolsProbe(command: URL(filePath: "/test/bin/claude"), listExists: true)
    static let listOnly = AIToolsProbe(command: nil, listExists: true)
    static let nothing = AIToolsProbe(command: nil, listExists: false)
}

/// A store with a double at every edge. It checks nothing until the test triggers a check.
@MainActor
final class AIToolsStoreFixture {
    /// Written out on purpose: a changed key would lose what users have chosen.
    private static let settingKey = "wega.aiTools.claudeCode.v1"

    let reader = FakeAIToolsReader()
    let refresher = FakeAIToolsRefresher()
    let results: FakeAIToolsResults
    let prober: FakeAIToolsProber
    let defaults: UserDefaults
    let store: AIToolsStore
    let tearDown: () -> Void

    /// `setting` is what is stored before the store exists; `nil` leaves the key absent.
    init(setting: Bool? = nil, probe: AIToolsProbe = .commandAndList, saved: AIToolsCheckResult? = nil) {
        results = FakeAIToolsResults(saved: saved)
        prober = FakeAIToolsProber(probe)
        (defaults, tearDown) = TestDefaults.isolated("ai-tools-store")
        if let setting { defaults.set(setting, forKey: Self.settingKey) }
        store = AIToolsStore(
            reader: reader,
            refresher: refresher,
            results: results,
            prober: prober,
            defaults: defaults,
            now: { [reader] in reader.now() }
        )
    }

    var storedSetting: Bool? { defaults.object(forKey: Self.settingKey) as? Bool }

    /// Runs one whole check, as „Sprawdź ponownie” starts it, that ends with `outcome`.
    func check(_ outcome: AIToolsCheckOutcome) async {
        store.checkAgain()
        reader.finish(reader.started, with: outcome)
        await checksEnded()
    }

    /// Waits until no check runs. Checks that were replaced meanwhile are not waited for; a test
    /// that needs one keeps its `runningCheck` from before.
    func checksEnded() async {
        while let check = store.runningCheck { await check.value }
    }
}
