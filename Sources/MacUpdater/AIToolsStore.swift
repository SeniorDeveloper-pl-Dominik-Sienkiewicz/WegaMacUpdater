import Combine
import Foundation
import MacUpdaterCore
import Observation

/// What Wega knows about the plugins of Claude Code: one object for the window, Settings and the
/// menu bar.
///
/// A plugin check runs beside the app check and shares nothing with it, so neither can delay or
/// fail the other. Checks may overtake each other, and the switch may be moved at any moment. Every
/// start therefore takes the next number, and so does everything that ends a check early; what
/// comes back under an older number is dropped, in memory and on disk.
@MainActor
@Observable
final class AIToolsStore {
    enum Section: Equatable {
        case off, firstRead, list, zeroPlugins, notFound, noPermission, damaged
    }

    /// Whether `result` still holds. Without a result only `afterFailure` says something: why there
    /// is none.
    enum Age: Equatable {
        case current
        /// Read from disk at launch; no check has succeeded since.
        case restored
        case afterFailure(AIToolsCheckFailure)
    }

    private static let settingKey = "wega.aiTools.claudeCode.v1"

    private(set) var result: AIToolsCheckResult?
    private(set) var age = Age.current
    /// The running refresh and the last outcomes, by the name of the catalog. Written here and in
    /// `AIToolsStore+Refresh.swift` only.
    var refreshes: [String: AIToolsRefreshState] = [:]
    /// What the user chose, or `nil` while the switch was never moved. The switch is then drawn
    /// from detection, which is not a choice and is not stored.
    private(set) var setting: Bool?
    /// The newest check while it runs; a replaced one is no longer here, even if it has not ended.
    private(set) var runningCheck: Task<Void, Never>?

    private var probe: AIToolsProbe
    /// Set from "not found" until the next check starts. When a probe finds Claude Code again in
    /// between, no check runs yet, so the section must not announce a first read.
    private var awaitsCheckAfterNotFound: Bool

    @ObservationIgnored private(set) var newestRun = 0
    /// The newest confirmed refresh, which ends together with its command. A stopped one stays here,
    /// because the next refresh waits for it.
    @ObservationIgnored var refreshTask: Task<Void, Never>?
    /// How the refresh ended, until the check that follows it has read the new date.
    @ObservationIgnored var endedRefresh: AIToolsRefreshEnd?
    /// The number taken when the switch was last turned off; a refresh confirmed before it is dropped.
    @ObservationIgnored private(set) var switchedOffRun = 0
    /// Called each time the user switches the section on.
    @ObservationIgnored var whenSwitchedOn: @MainActor () -> Void = {}
    @ObservationIgnored private var subscriptions: [AnyCancellable] = []

    private let reader: any AIToolsReading
    let refresher: any AIToolsRefreshing
    private let results: any AIToolsResultStoring
    private let prober: any AIToolsProbing
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date

    /// Looks for Claude Code at once, so that the first frame already knows whether the section is
    /// visible. It starts no check.
    init(
        reader: any AIToolsReading,
        refresher: any AIToolsRefreshing,
        results: any AIToolsResultStoring,
        prober: any AIToolsProbing,
        defaults: UserDefaults,
        now: @escaping @Sendable () -> Date
    ) {
        self.reader = reader
        self.refresher = refresher
        self.results = results
        self.prober = prober
        self.defaults = defaults
        self.now = now
        let probe = prober.probe()
        let setting = defaults.object(forKey: Self.settingKey) as? Bool
        self.probe = probe
        self.setting = setting
        awaitsCheckAfterNotFound = !probe.isFound
        guard let saved = results.load() else { return }
        if probe.isFound, setting != false {
            result = saved
            age = .restored
        } else {
            results.save(nil)
        }
    }

    // MARK: - What the screens read

    var section: Section {
        guard isClaudeCodeFound else { return .notFound }
        if setting == false { return .off }
        if let result, !result.plugins.isEmpty { return .list }
        // Before the empty result: a list that cannot be read is never shown as zero plugins.
        switch age {
        case .afterFailure(.noPermission): return .noPermission
        case .afterFailure(.damagedData): return .damaged
        case .current, .restored: break
        }
        if result != nil { return .zeroPlugins }
        return awaitsCheckAfterNotFound ? .notFound : .firstRead
    }

    var isChecking: Bool { runningCheck != nil }

    var isCommandFound: Bool { probe.command != nil }

    var isClaudeCodeFound: Bool { probe.isFound }

    /// The one number for the sidebar and the menu bar. A previous result gives none.
    var newerCount: Int { age == .current ? result?.newerCount ?? 0 : 0 }

    /// The saved switch, for a part of Wega that has no store.
    static func isSwitchedOff(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: settingKey) as? Bool == false
    }

    var isSectionVisible: Bool { setting == true || isClaudeCodeFound }

    var hasList: Bool { section == .list }

    var isSwitchOn: Bool { setting ?? isClaudeCodeFound }

    // MARK: - Triggers

    /// Checks once and then again whenever one of `signals` turns from off to on. A signal sends its
    /// present value first; when that is already on, it belongs to the check made here.
    func start(following signals: [AnyPublisher<Bool, Never>]) {
        subscriptions = signals.map { signal in
            signal.removeDuplicates().dropFirst().filter { $0 }.sink { [weak self] _ in
                MainActor.assumeIsolated { self?.startCheck() }
            }
        }
        startCheck()
    }

    func sectionOpened() { startCheck() }

    func checkAgain() { startCheck() }

    func setSwitch(_ on: Bool) {
        defaults.set(on, forKey: Self.settingKey)
        setting = on
        if on {
            whenSwitchedOn()
            startCheck()
        } else {
            switchedOffRun = replaceRunningCheck()
            stopRefresh()
            refreshes = [:]
            forgetResult()
            results.save(nil)
        }
    }

    /// Looks for Claude Code without reading its plugins.
    func probeAgain() {
        probe = prober.probe()
        if !probe.isFound { endAsNotFound() }
    }

    // MARK: - Checks

    func startCheck() {
        probeAgain()
        guard isClaudeCodeFound, setting != false else { return }
        let run = replaceRunningCheck()
        let commandFound = isCommandFound
        let time = now()
        awaitsCheckAfterNotFound = false
        runningCheck = Task { [weak self, reader] in
            // The reader throws only when it was cancelled, and a cancelled check changes nothing.
            let outcome = try? await reader.check(commandFound: commandFound, at: time)
            self?.end(run, with: outcome)
        }
    }

    /// Cancels the running check and takes the next number, which makes every earlier one old.
    @discardableResult
    private func replaceRunningCheck() -> Int {
        runningCheck?.cancel()
        runningCheck = nil
        newestRun += 1
        return newestRun
    }

    private func end(_ run: Int, with outcome: AIToolsCheckOutcome?) {
        guard run == newestRun else { return }
        runningCheck = nil
        switch outcome {
        case .result(let fresh):
            result = fresh
            age = .current
            results.save(fresh)
        case .failed(let cause):
            age = .afterFailure(cause)
        case .notFound:
            // Claude Code went away between the probe and the read.
            probe = AIToolsProbe(command: nil, listExists: false)
            endAsNotFound()
        case nil:
            break
        }
        showEndedRefresh()
    }

    private func endAsNotFound() {
        replaceRunningCheck()
        // Without a result there is nothing to remove, and a Mac without Claude Code gets no file.
        if result != nil { results.save(nil) }
        forgetResult()
        awaitsCheckAfterNotFound = true
        showEndedRefresh()
    }

    private func forgetResult() {
        result = nil
        age = .current
    }
}
