import Foundation
import MacUpdaterCore
import Synchronization
@testable import WegaMacUpdater

/// A source that answers when the test says so. Reads are numbered from 1 in the order they begin;
/// a cancellation does not end one, as with a reader that is stuck.
final class FakeAIToolsSource: AIToolsSourceProviding {
    private struct State {
        var begun = 0
        var waiting: [Int: CheckedContinuation<AIToolsSourceReading, Never>] = [:]
    }

    let source: AIToolsSource
    private let state = Mutex(State())

    init(_ source: AIToolsSource) {
        self.source = source
    }

    var reads: Int { state.withLock { $0.begun } }

    func read() async -> AIToolsSourceReading {
        await withCheckedContinuation { continuation in
            state.withLock { state in
                state.begun += 1
                state.waiting[state.begun] = continuation
            }
        }
    }

    /// Waits until read `number` has begun, or gives up after many more turns than that needs.
    @MainActor
    func began(_ number: Int) async {
        for _ in 0..<200_000 where reads < number { await Task.yield() }
    }

    func finish(_ number: Int, with page: AIToolsSourcePage) {
        let waiting = state.withLock { $0.waiting.removeValue(forKey: number) }
        waiting?.resume(returning: AIToolsSourceReading { page })
    }

    /// Lets every stuck read end, so that no test leaves a continuation behind.
    func finishAll() {
        for number in stride(from: 1, through: reads, by: 1) { finish(number, with: .sample("left over")) }
    }
}

extension AIToolsSourcePage {
    static func sample(_ summary: String, entries: [String] = ["reviewer"]) -> AIToolsSourcePage {
        AIToolsSourcePage(summary: summary, groups: [
            AIToolsSourceGroup(id: "all", entries: entries.map {
                AIToolsSourceEntry(id: $0, name: $0, explanation: "An invented item.")
            }),
        ])
    }
}

/// The store of the sources beside a plugin store with doubles at its edges.
@MainActor
final class AIToolsSourcesFixture {
    let skills = FakeAIToolsSource(.skills)
    let models = FakeAIToolsSource(.models)
    let wega: AIToolsStoreFixture
    let store: AIToolsSourcesStore

    init(setting: Bool? = nil, probe: AIToolsProbe = .commandAndList, isOtherToolFound: Bool = false,
         hasProviders: Bool = true) {
        wega = AIToolsStoreFixture(setting: setting, probe: probe)
        store = AIToolsSourcesStore(providers: hasProviders ? [models, skills] : [], plugins: wega.store,
                                    findOtherTool: { isOtherToolFound })
    }

    func summary(_ source: AIToolsSource) -> String? { store.readings[source]?.page().summary }

    func tearDown() {
        skills.finishAll()
        models.finishAll()
        wega.tearDown()
    }
}
