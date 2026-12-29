import AppKit
import Foundation
import MacUpdaterCore
import WegaSudoPolicy


enum UpdateStatus { case ready, checking, results }

/// Where a scan's derived values go: sidebar badges, the tab icon, the window footer and
/// Wega's mood line. They all live as `@State` in the view tree, which the language
/// re-key throws away — so `ScanStore` holds them as one replaceable bundle rather than
/// reaching into the view.
struct ScanSinks {
    var wegaState:      ((WegaState) -> Void)?
    var badgeChange:    ((Int) -> Void)?
    var errorCount:     ((Int) -> Void)?
    var activity:       ((UpdateActivity) -> Void)?
    var footerInfo:     ((Date?, Int) -> Void)?
    var categoryCounts: ((Int, Int) -> Void)?
    var undoableCount:  ((Int) -> Void)?
}

@MainActor
struct ScanStoreDependencies {
    typealias ManualScan = (BrewService, Set<String>) async -> (
        apps: [ManualOutdatedApp],
        failedChecks: Int
    )

    let operations: OperationCoordinator
    let upgrades: UpgradeCoordinator
    let caskAppPathResolver: CaskAppPathResolver
    /// Whether a restored `.app` path still points at something. Separate from the resolver's
    /// own existence check because it answers a different question at a different time: the
    /// resolver asks brew where a bundle *should* be, this asks whether yesterday's answer
    /// is still true before an icon is drawn from it.
    let bundleExists: (URL) -> Bool
    let manualScan: ManualScan
    let reportWindowScan: (MenuBarScanResult, String) -> Void
    var recordUpdateRun: (UpdateJournalEntry) -> Void
    let settleAppManagementPermission: ((Bool) -> Void)?
    let undoableUpdates: () -> [UndoableUpdate]
    var openAppStore: (URL) -> Bool = { _ in false }
    var historyJournal: UpdateRunJournal? = nil
    /// A test's stubbed manual scan. Tried first, before `manualScanWithProgress`, so a test that
    /// copies `.live` and sets this gets its stub rather than the real scanner `.live` carries.
    /// The app leaves it `nil`.
    var detailedManualScan: ((BrewService, Set<String>) async -> ManualScanReport)? = nil
    /// UXP-13 — the manual scan that also reports how many vendor apps have answered: the one
    /// `.live` runs. Tried after `detailedManualScan` and before the legacy `manualScan`.
    var manualScanWithProgress: ((BrewService, Set<String>, @escaping @Sendable (ManualScanProgress) async -> Void) async -> ManualScanReport)? = nil
    var checkVendorUpdate: @Sendable (ManualOutdatedApp) async throws -> VendorUpdateCompletionResult = {
        try await VendorUpdateCompletionChecker().check($0)
    }
    var reportVendorCheck: (ManualOutdatedApp, ManualOutdatedApp?, InstallationCheck?, Int, String) -> Void = { _, _, _, _, _ in
        /* only the live dependencies have a menu-bar agent to report to */
    }
    /// The Team ID "Zaufaj nowemu podpisowi" may accept: validated, never the signature's bare claim.
    var teamIDOfApp: @Sendable (URL) async -> String? = { appURL in
        await Task.detached { CodeSignatureVerifier.validatedTeamID(ofAppAt: appURL) }.value
    }
    var bundleIdentifierOfApp: (URL) -> String? = { CaskReplacementArtifactIdentity.bundleIdentifier(at: $0) }
    var stopDocker: @Sendable (URL) async -> DockerDesktopStopResult = {
        await DockerDesktopStopper().stop(bundleURL: $0)
    }
    var restartDocker: @Sendable (URL) async -> DockerDesktopRestartResult = {
        await DockerDesktopRestarter().restart(bundleURL: $0)
    }
    var teamIDLedger: TeamIDLedger = .shared
    var rollbackLedger: CaskRollbackLedger = .shared
    var confirmPublisherChange: @MainActor (ScanStore.PublisherChangePrompt) -> Bool = { PublisherChangeAlert.confirm($0) }
    /// F3 — the lock a window run, a manual install and a tap change take. The process-wide
    /// `UpgradeMutex.shared` in the app, so the background round and a migration are excluded;
    /// injectable like the background updater's, so a test's store has one of its own.
    var upgradeMutex: UpgradeMutex = .shared
    /// UXP-14 — when `brew update` last succeeded; decides whether a launch scan refreshes the catalog.
    var catalogStamp: BrewCatalogStamp = .none
    /// The scan's clock: the launch decision, the catalog's age and the stamp it writes.
    var now: @MainActor () -> Date = { Date() }
    /// Tells the menu bar whether this window is scanning, so its own automatic check stands down.
    var reportWindowScanRunning: @MainActor (Bool) -> Void = { _ in }
    /// Where a fully updated run records that the readiness card has done its job
    /// (`ReadinessPresentation.dismissedKey`, which the card reads through `@AppStorage`).
    var defaults: UserDefaults = .standard
    /// Owner decision 2026-11-21 — reads, now, whether the settings `sudo` reads can be trusted;
    /// `nil` when they can. A run asks at its start and before each cask that may ask for the
    /// administrator password. A test's store says it outright; `.live` asks the app's gate.
    var sudoPolicyDistrust: @MainActor () -> SudoPolicyDistrust? = { nil }
    /// Whether a window run may download now: network, battery, heat and disk, the same live
    /// preflight the background updater asks. The app's store keeps this default. A test's store
    /// says it outright, so the network of the Mac running the tests cannot postpone a run the
    /// test expects to finish.
    var resourceDecision: @MainActor (
        [String], [String: DownloadSizeProbeResult], [String: URL]
    ) async -> DownloadGate.Decision = { await DownloadResourcePreflight.decision(tokens: $0, downloadSizes: $1, appPaths: $2) }
    /// Which copy of an agent's command Terminal runs, looked at around a run that updates such a
    /// package. `nil` looks at nothing.
    var agentCommands: AgentCommandCheck?

    static let live = ScanStoreDependencies(
        operations: .shared,
        upgrades: .shared,
        caskAppPathResolver: CaskAppPathResolver(),
        bundleExists: { FileManager.default.fileExists(atPath: $0.path) },
        manualScan: { brewService, outdatedCasks in
            await ManualUpdateScanner(brewService: brewService).scan(
                brewOutdatedCasks: outdatedCasks
            )
        },
        reportWindowScan: { MenuBarAgent.shared.reportWindowScan($0, fingerprint: $1) },
        recordUpdateRun: { UpdateRunJournal().record($0) },
        settleAppManagementPermission: nil,
        undoableUpdates: { UpdateOperationStore.shared.undoableUpdates() },
        openAppStore: { NSWorkspace.shared.open($0) },
        historyJournal: UpdateRunJournal(),
        manualScanWithProgress: { brew, outdated, report in
            await ManualUpdateScanner(brewService: brew).scanReport(brewOutdatedCasks: outdated, onProgress: report)
        },
        reportVendorCheck: { item, remaining, check, count, fingerprint in
            MenuBarAgent.shared.reportVendorCheck(item: item, remaining: remaining, check: check, count: count, fingerprint: fingerprint)
        },
        catalogStamp: .defaults(.standard),
        reportWindowScanRunning: { MenuBarAgent.shared.setWindowScanRunning($0) },
        sudoPolicyDistrust: { SudoPasswordPromptGate.shared.check() },
        agentCommands: .live
    )
}
