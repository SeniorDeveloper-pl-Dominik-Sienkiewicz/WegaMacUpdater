import Foundation
import MacUpdaterCore

/// Everything `CleanupStore` reaches the system through. Tests replace every closure; `live` wires
/// the guarded file system, the process inspector, Homebrew and the shared operation coordinator.
struct CleanupStoreDependencies {
    /// The home the scan and the remover were built for; removal log lines show it as `~`.
    var home: URL
    var coordinator: OperationCoordinator
    var readPath: @Sendable () async -> CleanupPathReadResult
    var approximatePath: @Sendable () -> CleanupPathSnapshot
    var scan: @Sendable (CleanupPathSnapshot) async throws -> CleanupReport
    var remove: @Sendable (CleanupRemovalIntent) async -> CleanupRemovalOutcome
    var loadReport: @MainActor () -> CleanupReport?
    var saveReport: @MainActor (CleanupReport) throws -> Void
    var loadPath: @MainActor () -> CleanupPathSnapshot?
    var savePath: @MainActor (CleanupPathSnapshot) throws -> Void
    /// The Settings switch for the Files and Folders map (D10), read each time it is needed.
    var tccMapEnabled: @MainActor () -> Bool = { CleanupTCCMap.enabledByDefault }
    /// The "keep this copy" choices per tool, local to this user and never exported.
    var loadKeptCopies: @MainActor () -> [String: CleanupKeptCopy] = { [:] }
    var saveKeptCopies: @MainActor ([String: CleanupKeptCopy]) -> Void = { _ in }

    /// One guarded file system serves the scan, the approximate `PATH` and the remover, so every
    /// Cleanup read and every move to the Trash passes the protected-location guard. The project
    /// roots and the Files and Folders switch are read from Settings at every scan (the roots also
    /// at every removal's re-check), never cached here; `TCC.db` is opened only while it is on,
    /// and the switch is asked again just before the map is read.
    static var live: CleanupStoreDependencies {
        let home = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
        let tmpDirectory = URL(filePath: NSTemporaryDirectory(), directoryHint: .isDirectory)
        let shellPath = ProcessInfo.processInfo.environment["SHELL"] ?? SystemPaths.defaultLoginShell
        let fileSystem = GuardedCleanupFileSystem(
            base: LiveCleanupFileSystem(),
            guard: ProtectedLocationGuard(home: home, mounts: LiveMountTable())
        )
        let inspector = LiveProcessInspector()
        let brew = BrewService()
        let coordinator = OperationCoordinator.shared
        let projectRoots: @Sendable () -> [URL] = { CleanupProjectRoots.roots(from: .standard, home: home) }
        let tccMapEnabled: @Sendable () -> Bool = { UserDefaults.standard.bool(forKey: CleanupTCCMap.enabledKey) }
        let applicationDirectories = CleanupJetBrainsDetector.defaultApplicationDirectories(home: home)
        let remover = CleanupRemover(
            fileSystem: fileSystem, inspector: inspector, brewQuery: brew,
            brewRemoval: BrewServiceCleanupRemoval(brew: brew), coordinator: coordinator, home: home,
            today: Date.init,
            referenceRecheck: CleanupLiveReferenceRecheck(
                fileSystem: fileSystem, home: home, inspector: inspector,
                projectRoots: projectRoots, applicationDirectories: applicationDirectories
            )
        )
        return CleanupStoreDependencies(
            home: home,
            coordinator: coordinator,
            readPath: {
                await CleanupPathReader(
                    runner: ProcessRunner(), shellPath: shellPath, home: home, user: NSUserName(), now: Date.init
                ).read()
            },
            approximatePath: { CleanupApproximatePath.build(fileSystem: fileSystem, home: home) },
            scan: { path in
                try await CleanupScanner().scan(CleanupContext(
                    home: home, tmpDirectory: tmpDirectory, path: path, fileSystem: fileSystem,
                    inspector: inspector, brew: brew, brewPrefix: BinaryLocator().locateBrewPrefix(),
                    projectRoots: projectRoots(), applicationDirectories: applicationDirectories,
                    tccMap: tccMapEnabled()
                        ? CleanupSwitchGatedTCCDatabase(base: SQLiteCleanupTCCDatabase(home: home), isEnabled: tccMapEnabled)
                        : nil,
                    duplicateApplicationScan: ScanConfigurationStore.resolvedConfiguration()
                ))
            },
            remove: { await remover.execute($0) },
            loadReport: { CleanupReportFile(home: home).load() },
            saveReport: { try CleanupReportFile(home: home).save($0) },
            loadPath: { CleanupPathSnapshotFile().load() },
            savePath: { try CleanupPathSnapshotFile().save($0) },
            tccMapEnabled: tccMapEnabled,
            loadKeptCopies: { CleanupKeptCopies.load(from: .standard) },
            saveKeptCopies: { CleanupKeptCopies.save($0, to: .standard) }
        )
    }
}

/// State of the Cleanup ("Porządki") destination and the one operation it runs at a time: the
/// shell `PATH` read, a scan, or a confirmed removal followed by its rescan.
///
/// Held by the `App` above `.id(localization.language)`, like `ScanStore` and `MigrationStore`:
/// the re-key destroys the view tree, and a running scan or removal must outlive it.
@MainActor
final class CleanupStore: ObservableObject {
    @Published var duplicateReviewRequest: UUID?
    @Published var filePage = CleanupPage.tools
    lazy var installerReview = CleanupFileReviewStore(coordinator: dependencies.coordinator)
    lazy var xcodeReview = CleanupFileReviewStore(coordinator: dependencies.coordinator)

    enum Phase: Equatable {
        case idle
        case readingPath
        case scanning
        case removing(findingID: String)
    }

    private static let scanLeaseLabel = "cleanup.scan"

    @Published private(set) var report: CleanupReport?
    @Published private(set) var phase: Phase = .idle
    /// Counts the removals that took something off the disk (outcome `.removed`). Others watch
    /// this rather than `phase`: a removal that succeeds goes through `.scanning` before `.idle`.
    @Published private(set) var removalCount = 0
    /// The last `PATH` read from the login shell; nil until one succeeds.
    @Published private(set) var pathSnapshot: CleanupPathSnapshot?
    @Published private(set) var lastOutcome: CleanupRemovalOutcome?
    @Published private(set) var pathReadResult: CleanupPathReadResult?
    /// The last scan ended in an error other than a cancellation, so the report on screen is older
    /// than the user's request. Cleared when a scan starts.
    @Published private(set) var lastScanFailed = false
    /// The last scan was stopped, so the report on screen is the one from before it. Cleared when
    /// a scan starts.
    @Published private(set) var lastScanCancelled = false
    /// How the last batch from the tools page ended: what it removed and, when it stopped early,
    /// which item stopped it and why. Nil until a batch ends; cleared when the next batch starts.
    @Published private(set) var lastBatch: CleanupBatchResult?
    /// A batch from the tools page waiting at an item in use for the user's acknowledgement, with
    /// `phase` back at idle. Any other operation that starts drops it.
    @Published private(set) var pausedBatch: CleanupPausedBatch?

    /// The running operation `phase` names. Internal so tests can await it.
    private(set) var task: Task<Void, Never>?

    private let dependencies: CleanupStoreDependencies
    private var settingsObserver: (any NSObjectProtocol)?
    /// Which copy of each duplicated tool the user keeps, by lowercased tool name.
    private var keptCopies: [String: CleanupKeptCopy]
    /// A dropped batch had removed something and no scan has completed since. The next completed
    /// scan clears it; an operation that ends without one runs that rescan as it ends.
    private var rescanPending = false

    /// The home the report was scanned under; the view and the exports write it as `~`.
    var home: URL { dependencies.home }

    init(dependencies: CleanupStoreDependencies = .live) {
        self.dependencies = dependencies
        let keptCopies = dependencies.loadKeptCopies()
        self.keptCopies = keptCopies
        report = dependencies.loadReport().map { CleanupKeepChoice.apply(keptCopies, to: $0) }
        pathSnapshot = dependencies.loadPath()
        applyTCCMapSetting()
        settingsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyTCCMapSetting() }
        }
    }

    isolated deinit {
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
    }

    /// Runs the user's login shell once. Only a captured `PATH` replaces the stored one; an
    /// unsupported shell or a failed read leaves it and is reported through `pathReadResult`. A
    /// stopped read changes nothing and shows no error.
    func readPath() {
        start(.readingPath) {
            self.pathReadResult = nil
            let result = await self.dependencies.readPath()
            guard result != .cancelled else { return }
            self.pathReadResult = result
            guard case .captured(let snapshot) = result else { return }
            self.pathSnapshot = snapshot
            self.persist("PATH") { try self.dependencies.savePath(snapshot) }
            if self.report != nil {
                self.phase = .scanning
                await self.performScan()
            }
        }
    }

    /// Scans with the stored shell `PATH`, or with the approximate one when none was read.
    func scan() {
        start(.scanning) { await self.performScan() }
    }

    /// Stops a running scan, which leaves the previous report in place, or a running `PATH` read,
    /// which leaves the stored `PATH`. A removal is never cancelled: a `brew uninstall` killed
    /// halfway leaves a half-removed package behind.
    func cancel() {
        guard phase == .scanning || phase == .readingPath else { return }
        task?.cancel()
    }

    /// Keeps the copy `findingID` names and resolves its tool's other copies against it at once,
    /// without a scan. Only while nothing runs, and only for a copy that offers the choice; the
    /// default copy chosen explicitly is remembered too, so a later `PATH` change does not move it.
    func keep(_ findingID: String) {
        guard phase == .idle, let report,
              let finding = report.findings.first(where: { $0.id == findingID && $0.candidate != nil }),
              let source = finding.source else { return }
        keptCopies[finding.tool.lowercased()] = CleanupKeptCopy(path: finding.path.path, source: source)
        dependencies.saveKeptCopies(keptCopies)
        let resolved = CleanupKeepChoice.apply(keptCopies, to: report)
        self.report = resolved
        persist("raportu") { try dependencies.saveReport(resolved) }
    }

    /// While the Files and Folders switch is off, a map in the stored report is forgotten at once,
    /// also under a running scan or removal: the report on screen, its saved copy and so every
    /// export lose the D10 findings and notes. All of it runs on the main actor, and the report a
    /// running scan stores follows the switch as well.
    func applyTCCMapSetting() {
        guard let report, let kept = reportFollowingTCCMapSetting(report) else { return }
        self.report = kept
        persist("raportu") { try dependencies.saveReport(kept) }
    }

    /// Carries out one confirmed removal; the remover re-validates it under a write lease. Only a
    /// `.removed` outcome is logged and followed by a rescan; any other outcome is left for the
    /// view to explain through `lastOutcome`.
    ///
    /// Another window shares this store, so the report can change under an open sheet. A
    /// confirmation the report no longer backs (the finding is gone, or its keep state, reason or
    /// action moved) starts nothing and reads `.changedSinceScan`: the disk rechecks cannot see a
    /// copy the user has since chosen to keep.
    func remove(_ intent: CleanupRemovalIntent) {
        guard phase == .idle else { return }
        guard reportStillBacks(intent.finding) else {
            lastOutcome = .changedSinceScan
            dropPausedBatch()
            runPendingRescan()
            return
        }
        start(.removing(findingID: intent.finding.id)) {
            self.lastOutcome = nil
            let outcome = await self.removeItemOfRunningRemoval(intent)
            self.lastOutcome = outcome
            guard outcome == .removed else { return }
            await self.rescanAfterRemoval()
        }
    }

    /// One item of a running removal, single or batch: names it in `phase`, reads
    /// `.changedSinceScan` when the report no longer backs it, otherwise sends it through the
    /// guarded remover (which re-validates it under a write lease) and counts and logs it when it
    /// went. Only inside an operation `start(.removing(...))` began.
    func removeItemOfRunningRemoval(_ intent: CleanupRemovalIntent) async -> CleanupRemovalOutcome {
        guard case .removing = phase else { return .notRemovable }
        phase = .removing(findingID: intent.finding.id)
        guard reportStillBacks(intent.finding) else { return .changedSinceScan }
        let outcome = await dependencies.remove(intent)
        if outcome == .removed {
            removalCount += 1
            WegaLog.info(.app, Self.removalLogLine(for: intent.finding, home: dependencies.home))
        }
        return outcome
    }

    /// The one rescan after a removal took something off the disk, still inside its operation.
    func rescanAfterRemoval() async {
        phase = .scanning
        await performScan()
    }

    /// Publishes how a batch ended, or clears it as the next batch starts.
    func publishBatchResult(_ result: CleanupBatchResult?) {
        lastBatch = result
    }

    /// Holds a batch that stopped at an item in use. A rescan still owed by a batch it took over
    /// from moves into it, so it runs when this batch ends rather than dropping it now.
    func holdPausedBatch(_ paused: CleanupPausedBatch) {
        pausedBatch = CleanupPausedBatch(
            stop: paused.stop, remaining: paused.remaining, removedCount: paused.removedCount,
            removedAny: paused.removedAny || rescanPending
        )
        rescanPending = false
    }

    /// Hands the paused batch to whoever resumes or cancels it, and forgets it.
    func takePausedBatch() -> CleanupPausedBatch? {
        defer { pausedBatch = nil }
        return pausedBatch
    }

    /// Forgets the paused batch as another operation starts; its removals leave a rescan pending.
    private func dropPausedBatch() {
        guard let dropped = takePausedBatch() else { return }
        WegaLog.info(.app, "Porządki: wstrzymana partia porzucona.")
        if dropped.removedAny {
            rescanPending = true
        }
    }

    private func runPendingRescan() {
        guard rescanPending, phase == .idle else { return }
        rescanPending = false
        scan()
    }

    private func reportStillBacks(_ confirmed: CleanupFinding) -> Bool {
        guard let current = report?.findings.first(where: { $0.id == confirmed.id }) else { return false }
        return current.candidate?.keep == confirmed.candidate?.keep
            && current.reason == confirmed.reason
            && current.action == confirmed.action
    }

    /// The finding's path with `~` for the home and the kind of action taken. Never the processes
    /// that used it: their arguments can carry tokens.
    static func removalLogLine(for finding: CleanupFinding, home: URL) -> String {
        let path = CleanupReportRenderer.tildePath(finding.path.path, home: home)
        return "Porządki: usunięto \(path) (\(actionKind(finding.action)))"
    }

    private static func actionKind(_ action: CleanupAction) -> String {
        switch action {
        case .trash: "trash"
        case .trashBatch: "trash-batch"
        case .brew(.uninstallFormula): "brew uninstall"
        case .brew(.uninstallCask): "brew uninstall --cask"
        case .brew(.cleanup): "brew cleanup"
        case .command: "command"
        case .instruction: "instruction"
        case .uninstallApp: "uninstall app"
        case .none: "none"
        }
    }

    /// Starts `work` unless another operation is running, dropping a paused batch; `phase`
    /// returns to idle when it ends, a switch turned off meanwhile is applied to the report the
    /// operation left, and a rescan a dropped batch still owes runs then.
    func start(_ phase: Phase, _ work: @escaping @MainActor () async -> Void) {
        guard self.phase == .idle else { return }
        dropPausedBatch()
        self.phase = phase
        task = Task {
            await work()
            self.phase = .idle
            self.task = nil
            self.applyTCCMapSetting()
            self.runPendingRescan()
        }
    }

    /// `report` without its D10 findings and notes when the switch is off and it holds any;
    /// nil when it already follows the switch.
    private func reportFollowingTCCMapSetting(_ report: CleanupReport) -> CleanupReport? {
        let holdsMap = report.findings.contains { $0.detector == .tccMap }
            || report.notes.contains { $0.detector == .tccMap }
        guard holdsMap, !dependencies.tccMapEnabled() else { return nil }
        return CleanupReport(
            createdAt: report.createdAt, path: report.path,
            findings: report.findings.filter { $0.detector != .tccMap },
            notes: report.notes.filter { $0.detector != .tccMap },
            skippedProtected: report.skippedProtected
        )
    }

    /// Under a read lease, so no removal or update changes the disk while the scan reads it. A map
    /// read before the switch went off is dropped before the report is stored or saved.
    private func performScan() async {
        lastScanFailed = false
        lastScanCancelled = false
        let storedPath = pathSnapshot
        let approximatePath = dependencies.approximatePath
        let scan = dependencies.scan
        do {
            let scanned = try await dependencies.coordinator.withRead(label: Self.scanLeaseLabel) {
                try await scan(storedPath ?? approximatePath())
            }
            let report = resolvedForKeptCopies(reportFollowingTCCMapSetting(scanned) ?? scanned)
            self.report = report
            lastScanFailed = false
            rescanPending = false
            persist("raportu") { try dependencies.saveReport(report) }
        } catch is CancellationError {
            lastScanCancelled = true
            WegaLog.info(.app, "Porządki: skan anulowany, poprzedni raport zostaje.")
        } catch {
            lastScanFailed = true
            WegaLog.warning(.app, "Porządki: skan nie powiódł się (\(type(of: error))).")
        }
    }

    /// A remembered choice whose copy the scan no longer found, at that path and from that source,
    /// is dropped for good; the rest decide the report.
    private func resolvedForKeptCopies(_ report: CleanupReport) -> CleanupReport {
        let valid = CleanupKeepChoice.validChoices(keptCopies, in: report)
        if valid != keptCopies {
            keptCopies = valid
            dependencies.saveKeptCopies(valid)
        }
        return CleanupKeepChoice.apply(valid, to: report)
    }

    /// A failed write costs only the copy shown at the next launch, so it is logged, not raised.
    private func persist(_ what: String, _ write: () throws -> Void) {
        do {
            try write()
        } catch {
            WegaLog.warning(.app, "Porządki: nie zapisano \(what) (\(type(of: error))).")
        }
    }
}
