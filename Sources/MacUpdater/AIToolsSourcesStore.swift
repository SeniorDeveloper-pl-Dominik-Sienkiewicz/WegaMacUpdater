import Dispatch
import Foundation
import MacUpdaterCore
import Observation

/// A page of „Narzędzia AI”.
enum AIToolsPage: Hashable, Sendable {
    /// The plugins of Claude Code, which `AIToolsStore` checks.
    case plugins
    case source(AIToolsSource)
}

/// What the other sources of „Narzędzia AI” gave when the user last opened them.
///
/// Every source is read on its own, only when its page is opened or „Sprawdź ponownie” is pressed.
/// A read takes the next number; an answer under an older number is dropped. The answers stay in
/// memory only and are forgotten when the switch of the section is turned off.
@MainActor
@Observable
final class AIToolsSourcesStore {
    private(set) var page = AIToolsPage.plugins
    private(set) var readings: [AIToolsSource: AIToolsSourceReading] = [:]
    /// The newest read of each source while it runs; a replaced one is no longer here.
    private(set) var runningReads: [AIToolsSource: Task<Void, Never>] = [:]
    /// Whether this Mac has an AI tool other than Claude Code, by existence tests alone.
    private(set) var isOtherToolFound: Bool

    @ObservationIgnored private var newestRun = 0
    @ObservationIgnored private var look: Task<Void, Never>?
    @ObservationIgnored private var newestRuns: [AIToolsSource: Int] = [:]

    private let providers: [AIToolsSource: any AIToolsSourceProviding]
    private let plugins: AIToolsStore
    private let findOtherTool: @Sendable () -> Bool

    /// Looks for the other tools at once, so that the first frame already knows whether the section
    /// is visible. It reads no source.
    init(providers: [any AIToolsSourceProviding], plugins: AIToolsStore,
         findOtherTool: @escaping @Sendable () -> Bool) {
        self.providers = Dictionary(providers.map { ($0.source, $0) }, uniquingKeysWith: { first, _ in first })
        self.plugins = plugins
        self.findOtherTool = findOtherTool
        isOtherToolFound = !providers.isEmpty && findOtherTool()
    }

    // MARK: - What the screens read

    /// The sources in the order of the picker.
    var sources: [AIToolsSource] { AIToolsSource.allCases.filter { providers[$0] != nil } }

    var isSwitchedOff: Bool { plugins.setting == false }

    /// An untouched switch is drawn from what this Mac has.
    var isSwitchOn: Bool { plugins.isSwitchOn || (plugins.setting == nil && isOtherToolFound) }

    var isSectionVisible: Bool { plugins.isSectionVisible || isOtherToolFound }

    /// Whether the open page has rows, which the side panel needs.
    var hasRows: Bool {
        switch page {
        case .plugins: plugins.hasList
        case .source(let source): readings[source]?.page().groups.contains { !$0.entries.isEmpty } ?? false
        }
    }

    // MARK: - Triggers

    /// Shows `page`. A source is read again; the plugin page starts its own check when it appears.
    func open(_ page: AIToolsPage) {
        self.page = page
        if case .source(let source) = page { checkAgain(source) }
    }

    func checkAgain(_ source: AIToolsSource) {
        guard !isSwitchedOff, let provider = providers[source] else { return }
        runningReads[source]?.cancel()
        newestRun += 1
        let run = newestRun
        newestRuns[source] = run
        runningReads[source] = Task { [weak self] in
            let reading = await provider.read()
            self?.end(run, of: source, with: reading)
        }
    }

    /// Moves the one switch of the section. Off also forgets what every source gave.
    func setSwitch(_ on: Bool) {
        plugins.setSwitch(on)
        guard !on else { return }
        runningReads.values.forEach { $0.cancel() }
        runningReads = [:]
        newestRuns = [:]
        readings = [:]
    }

    /// Looks for the other tools without reading them.
    /// The last answer stands until the new one is there, so a home folder on a disk that does not
    /// answer cannot freeze the window. Returns the look under way.
    @discardableResult
    func probeAgain() -> Task<Void, Never>? {
        guard !providers.isEmpty, look == nil else { return look }
        look = Task { [weak self, findOtherTool] in
            // Not a task: a look that never returns must not hold a thread of the concurrency pool.
            let found = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: findOtherTool()) }
            }
            self?.isOtherToolFound = found
            self?.look = nil
        }
        return look
    }

    // MARK: - Private

    private func end(_ run: Int, of source: AIToolsSource, with reading: AIToolsSourceReading) {
        guard run == newestRuns[source] else { return }
        runningReads[source] = nil
        readings[source] = reading
    }
}
