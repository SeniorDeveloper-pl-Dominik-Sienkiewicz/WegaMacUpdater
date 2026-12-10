import SwiftUI
import AppKit
import MacUpdaterCore

struct UninstallView: View {
    var onWegaState: ((WegaState) -> Void)?
    /// An app bundle a Cleanup row handed over; selected once, after the first scan lists it.
    var preselection: URL? = nil
    var onPreselectionUsed: () -> Void = {}
    var duplicateBundleIdentifier: String?
    var onEndDuplicateReview: () -> Void = {}
    var onReviewPreselectedCopies: ((String) -> Void)?

    @EnvironmentObject private var model: AppViewModel
    /// The Settings window hosts the helper card that turns Wega's helper on.
    @Environment(\.openSettings) private var openSettings

    @State private var apps:          [ApplicationInfo] = []
    @State private var duplicateReview: UninstallDuplicateReview?
    @State private var copyInventory = UninstallCopyPlan()
    @State private var pendingCopies = UninstallCopyPlan()
    @State private var protections:    [String: UninstallProtection] = [:]
    @State private var selected:       Set<String>       = []
    @State private var search:         String            = ""
    /// UXP-23 — ⌘F focuses the search field below.
    @FocusState private var searchFocused: Bool
    @StateObject private var operations = UninstallCoordinator()
    /// What the uninstall changes is what the inventory lists; it is told once the run ends.
    @EnvironmentObject private var inventory: InventoryStore
    /// The stores whose finished actions make the Inventory's read stale, as on the Inventory screen.
    @EnvironmentObject private var scanStore: ScanStore
    @EnvironmentObject private var migration: MigrationStore
    @EnvironmentObject private var cleanup: CleanupStore
    @State private var filter: UninstallFilter = .all
    /// Set once "Duże" or the review needs sizes; the measurement then follows each new read.
    @State private var measuresFootprints = false
    @State private var bandCollapsed = false
    private let announcer: any AccessibilityAnnouncing = LiveAccessibilityAnnouncer()
    @State private var showDialog:     Bool              = false
    /// UX-01: the exact installations named by the confirmation. Execution
    /// consumes this frozen collection instead of resolving selection through a filter
    /// for a second time after consent.
    @State private var pendingUninstallTargets: [ApplicationInfo] = []
    /// REL-14: whether the scan behind `pendingUninstallTargets` was incomplete, frozen
    /// at confirmation time so the dialog can warn that the target list may be partial.
    @State private var pendingScanIncomplete: Bool = false
    /// UX-13: home-folder leftovers found for the non-brew targets, planned by the coordinator
    /// before the confirm sheet opens so it can offer them as checkboxes.
    @State private var pendingLeftoverGroups: [LeftoverGroup] = []
    /// The cask catalog could not be loaded for the sheet, so no Homebrew zap list was used.
    @State private var pendingLeftoverCatalogUnavailable: Bool = false
    /// The scan behind the sheet could not read the applications, frozen when the sheet opens.
    @State private var pendingApplicationsIncomplete: Bool = false
    /// Paths explicitly selected for the Trash in this confirmation.
    @State private var selectedLeftovers: Set<String> = []
    /// The running state of `pendingUninstallTargets`, computed when the sheet opens.
    @State private var pendingRunningStates: [String: RunningApplicationResolution] = [:]
    /// The sheet is being prepared (routes and leftovers awaited); a second press is ignored.
    @State private var isPreparingDialog: Bool = false
    /// The review as the sheet opened and the apps taken out of it since, in order.
    @State private var reviewOpened: UninstallReviewList?
    @State private var reviewRemoved: [String] = []
    @State private var forceQuitApps: [ApplicationInfo] = []
    @State private var showForceQuit: Bool = false
    @State private var forceQuitAnswer: CheckedContinuation<UninstallForceQuitChoice, Never>?
    /// REL-14: why the last scan could not read a source. Kept apart from `result`, so a run's
    /// result never hides a scan error that is already on screen.
    @State private var scanError:      String?
    /// The apps the last run did not remove — summary line and rows — kept together so a
    /// refresh never leaves a row or its button without its explanation.
    @State private var result:         UninstallResultReport?
    /// The route each non-brew target would take, computed when the sheet opens.
    @State private var pendingRoutes: [String: UninstallRouteDecision] = [:]
    /// REL-14: the last scan failed to read one or more sources. Distinguishes an empty
    /// machine from a failed scan and drives the incomplete-data warning before uninstall.
    @State private var scanFailed:     Bool              = false
    /// The last scan could not read the applications, so the list of other installed apps that
    /// may still use a leftover is partial. A Homebrew failure alone does not count.
    @State private var applicationsSourceFailed: Bool    = false
    @State private var banner:         BannerData?

    private var isLoading: Bool { operations.isScanning }
    private var isUninstalling: Bool { operations.isUninstalling || operations.isQuitting }

    /// REL-14: resolves the list body between loading, a failed scan, an empty machine
    /// and populated results, so a scan failure is never shown as "no apps found".
    private var listState: UninstallListState {
        UninstallListState.resolve(isLoading: isLoading, appsEmpty: appRows.isEmpty, scanFailed: scanFailed)
    }

    private var appRows: [ApplicationInfo] {
        if duplicateBundleIdentifier != nil { return duplicateReview?.visibleApps ?? [] }
        return apps
    }

    private var changes: InventoryChangeStamp {
        InventoryChangeStamp.current(scan: scanStore, migration: migration, cleanup: cleanup, menuBar: MenuBarAgent.shared)
    }

    /// The sizes measured for the Inventory's current read; `nil` until then. A failed measurement
    /// leaves every size unknown, so "Duże" lists nothing instead of reading forever.
    private var currentFootprints: [InstallationIdentity: InventoryFootprint]? {
        if let measurement = inventory.footprintMeasurement, measurement.readAt == inventory.lastReadAt {
            return measurement.sizes
        }
        return inventory.lastReadAt != nil && inventory.footprintFailureRead == inventory.lastReadAt ? [:] : nil
    }

    private var measurementRequest: Date? {
        measuresFootprints && !inventory.isScanning ? inventory.lastReadAt : nil
    }

    /// The pill in effect: the duplicate review hides the pills and lists every copy.
    private var pillResult: UninstallFilter.Result {
        let evidence = UninstallFilter.Evidence(
            activity: inventory.lastReadAt == nil ? nil : inventory.activity, footprints: currentFootprints, now: .now
        )
        return (duplicateBundleIdentifier == nil ? filter : .all).result(for: appRows, evidence: evidence)
    }

    /// Search applies within the pill; the selection outlives both.
    private var filtered: [ApplicationInfo] {
        guard case .apps(let shown) = pillResult else { return [] }
        guard !search.isEmpty else { return shown }
        return shown.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private var bandState: ToolMiniBandState { Self.bandState(for: listState) }

    private var bandSummary: String {
        if bandState == .failed { return tr("Skan się nie powiódł") }
        if let duplicateBundleIdentifier {
            return trf("Kilka kopii aplikacji %@", duplicateReview?.visibleApps.first?.name ?? duplicateBundleIdentifier)
        }
        return UninstallSelectionSummary(selected: targets, footprints: currentFootprints).text
    }

    /// REL-16: uninstalling is destructive, so a copy the user cannot tell apart
    /// from another must not be offered as a bare name — these rows show where
    /// the copy lives.
    private var ambiguousBundleIds: Set<String> {
        InstallationInventory.ambiguousBundleIdentifiers(apps)
    }

    private func showsLocation(_ app: ApplicationInfo) -> Bool {
        app.bundleIdentifier.map(ambiguousBundleIds.contains) ?? false
    }

    private var targets: [ApplicationInfo] {
        UninstallSelection.targets(filtered: appRows, selected: selected, protections: protections)
    }

    private var visibleSelectedCount: Int {
        UninstallSelection.targets(filtered: filtered, selected: selected, protections: protections).count
    }

    private var selectableCount: Int {
        UninstallSelection.selectable(filtered, protections: protections).count
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                band
                pillRow
                effectsCaption
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)

            if let scanError, !appRows.isEmpty {
                ErrorBanner(message: scanError).padding(.horizontal, 16).padding(.bottom, 8)
            }
            if let b = banner {
                BannerView(data: b) { banner = nil }.padding(.horizontal, 16).padding(.bottom, 8)
            }
            if let result {
                UninstallResultList(report: result, onAction: perform) { self.result = nil }
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
            list
        }
        .onGeometryChange(for: Bool.self) { ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height) } action: { bandCollapsed = $0 }
        .wegaCompanionHidden(Self.hidesCompanion(bandState))
        // UX-11c — native `.searchable` in place of the header's hand-built search field.
        .searchable(text: $search, prompt: tr("Szukaj…"))
        .searchFocused($searchFocused)
        .receivesSearchFocusRequests(on: .uninstall) { searchFocused = true }
        .sheet(isPresented: $showDialog) {
            UninstallDialog(
                targets:     pendingUninstallTargets,
                duplicateReview: duplicateBundleIdentifier != nil,
                keptCopies: Dictionary(uniqueKeysWithValues: pendingUninstallTargets.compactMap { app in
                    if case .blocked = pendingRoutes[app.id] { return nil }
                    let kept = pendingCopies.keptPaths(for: app)
                    return kept.isEmpty ? nil : (app.id, kept)
                }),
                scanIncomplete: pendingScanIncomplete,
                leftoverGroups: pendingLeftoverGroups,
                leftoverCatalogUnavailable: pendingLeftoverCatalogUnavailable,
                applicationsIncomplete: pendingApplicationsIncomplete,
                measureLeftover: { [operations] in await operations.measureLeftover($0) },
                runningStates: pendingRunningStates,
                routes: pendingRoutes,
                isRefreshing: operations.isScanning,
                sizes: Dictionary(uniqueKeysWithValues: pendingUninstallTargets.compactMap { app in sizeText(app).map { (app.id, $0) } }),
                keptNote: { [review = currentReview] in review?.keptNote(for: $0) },
                onRemove: removeFromReview,
                selectedLeftovers: $selectedLeftovers,
                onCancel: cancelUninstall,
                onConfirm: confirmUninstall
            )
        }
        .sheet(
            isPresented: $showForceQuit,
            onDismiss: { answerForceQuit(.cancel) },
            content: { UninstallForceQuitSheet(apps: forceQuitApps, onChoice: answerForceQuit) }
        )
        .wegaAttention(showDialog || showForceQuit || scanError != nil)
        .task(id: duplicateBundleIdentifier) {
            selected.removeAll()
            duplicateReview = nil
            await scan()
        }
        .task {
            if inventory.needsRead(given: changes) {
                await inventory.scan(model: model, changes: changes) { state in onWegaState?(state) }
            }
        }
        .task(id: measurementRequest) {
            if let read = measurementRequest { await inventory.measureFootprints(for: read) }
        }
        .onChange(of: filter) { _, pill in
            if pill == .large { measuresFootprints = true }
        }
    }

    private var band: some View {
        ToolMiniBand(
            title: tr("Odinstaluj aplikacje"),
            summary: bandSummary,
            action: ToolMiniBandAction(title: tr("Przejrzyj i odinstaluj")) { openReview() },
            state: bandState,
            isCollapsed: bandCollapsed
        )
        .disabled(targets.isEmpty || isLoading || isUninstalling || isPreparingDialog)
    }

    private var pillRow: some View {
        HStack(spacing: 8) {
            if duplicateBundleIdentifier == nil {
                ForEach(UninstallFilter.allCases, id: \.self) { pill in
                    WegaPill(label: pill.title, count: pill == .all ? appRows.count : nil, value: pill, selection: $filter)
                        .accessibilityValue(pill == .all ? trp("%@ aplikacji", appRows.count) : "")
                }
                Spacer(minLength: 8)
                Button(action: toggleAll) {
                    Label(
                        visibleSelectedCount > 0 && visibleSelectedCount == selectableCount
                            ? tr("Odznacz widoczne") : tr("Zaznacz widoczne"),
                        systemImage: selectAllSymbol
                    )
                }
                .buttonStyle(WegaSecondaryButtonStyle())
                .disabled(selectableCount == 0 || isLoading || isPreparingDialog || isUninstalling)
                .accessibilityValue(trf("%@ z %@ zaznaczonych", "\(visibleSelectedCount)", "\(selectableCount)"))
            } else {
                Spacer(minLength: 8)
                Button(tr("Wszystkie aplikacje"), action: onEndDuplicateReview)
                    .buttonStyle(WegaSecondaryButtonStyle())
                    .disabled(isUninstalling || isPreparingDialog)
            }
            Button { Task { await refresh() } } label: {
                Label(tr("Odśwież"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(WegaSecondaryButtonStyle())
            .disabled(isLoading || isUninstalling || isPreparingDialog)
        }
    }

    private var effectsCaption: some View {
        HStack {
            Text(duplicateBundleIdentifier == nil
                 ? tr("Brew casks → brew uninstall  ·  pozostałe → Kosz")
                 : tr("Wybierz jedną kopię do odinstalowania. Dane aplikacji zostaną zachowane."))
                .font(.wega(.subheadline, monospaced: true))
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    @ViewBuilder
    private var list: some View {
        if isLoading {
            Spacer()
            SniffingScene(
                caption: tr("Skanowanie aplikacji…"),
                thoughts: [
                    tr("Co tu można wynieść?"),
                    tr("Sniff sniff… kandydat"),
                    tr("Łapię zapach Library/Caches"),
                    tr("Mhm, czy używasz tego jeszcze?"),
                    tr("Bundle ID… znajomy"),
                    tr("Kto zostawił tę apkę?"),
                    tr("Czy brew o tym wie?"),
                    tr("Mhm… stare receipty"),
                    tr("Pachnie zajętym miejscem"),
                    tr("Aport albo zostaw?")
                ],
                wegaSize: 110,
                height: 150
            )
            .padding(.vertical, 12)
            Spacer()
        } else if listState == .scanFailed {
            // REL-14: a failed scan must not read as "no apps"; "Odśwież" above is its retry.
            ErrorBanner(message: tr("Nie udało się odczytać listy zainstalowanych aplikacji. Spróbuj ponownie."))
                .padding(.horizontal, 16)
            Spacer()
        } else if listState == .empty {
            EmptyHero(
                pose: .idle,
                title: duplicateBundleIdentifier == nil ? tr("Brak aplikacji") : tr("Brak kolejnej kopii"),
                message: duplicateBundleIdentifier == nil ? tr("Nie znaleziono żadnych zainstalowanych aplikacji.")
                    : tr("W tym skanie nie znaleziono już kilku kopii tej aplikacji.")
            )
        } else if pillResult == .reading {
            Spacer()
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(UninstallFilter.readingMessage)
            }
            .font(.wega(.callout))
            .foregroundStyle(.secondary)
            Spacer()
        } else if filtered.isEmpty {
            ContentUnavailableView.search(text: search)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filtered) { app in row(app) }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private func row(_ app: ApplicationInfo) -> some View {
        let protection = protections[app.id]
        let isSelected = protection == nil && selected.contains(app.id)
        let reason = protection.map(UninstallProtectionPresentation.protectionReason)
        HStack(spacing: 4) {
            // UX-02 — a real `Toggle`, so the circle announces itself as a checkbox with a state.
            // Its label names a duplicate copy's location and any protection (REL-16), which the
            // family row's own circle, labelled with the name alone, would not.
            Toggle(isOn: selectionToggleBinding(isOn: isSelected) { toggle(app.id) }) { EmptyView() }
                .toggleStyle(WegaQueueToggleStyle())
                .labelsHidden()
                .disabled(protection != nil || isUninstalling || isPreparingDialog)
                .accessibilityLabel(selectionAccessibilityLabel(for: app, showsLocation: showsLocation(app), protectionReason: reason))
            WegaFamilyRow(
                icon: protection == nil ? "app" : "lock",
                title: app.name,
                detail: rowDetail(app, protectionReason: reason),
                value: sizeText(app)
            )
        }
        .padding(.leading, 6)
        .queueRowSelection(isSelected)
        // UX-11d: right-click gives the row the actions it otherwise lacked — reveal it in
        // Finder, copy its path, or toggle its removal selection.
        .contextMenu { rowContextMenu(for: app, isSelected: isSelected, canToggle: protection == nil) }

        if protection == .wegaItself {
            Link(tr("Jak usunąć Wegę i jej pomocnika"), destination: AppEndpoints.shared.uninstallGuideURL)
                .font(.wega(.callout))
                .padding(.leading, 54)
                .padding(.bottom, 8)
        }

        Divider().opacity(0.4).padding(.leading, 54)
    }

    private func perform(_ action: UninstallResultAction) {
        switch action {
        case .showInFinder(let url):
            NSWorkspace.shared.activateFileViewerSelecting([url])
        case .openTrash:
            if let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first {
                NSWorkspace.shared.open(trash)
            }
        case .openAppManagementSettings:
            NSWorkspace.shared.open(AppManagementSettings.paneURL)
        case .openHelperSettings:
            SettingsRoute.shared.open(.helper, with: openSettings)
        }
    }

    /// UX-11d: the row's right-click menu. Its contents live in `AppRowContextMenu` so the
    /// wording and ordering are unit-testable; this renders them and routes each selection.
    @ViewBuilder
    private func rowContextMenu(for app: ApplicationInfo, isSelected: Bool, canToggle: Bool) -> some View {
        ForEach(AppRowContextMenu.items(isSelected: isSelected, canToggle: canToggle)) { item in
            Button {
                performRowAction(item.action, for: app)
            } label: {
                Label(item.title, systemImage: item.systemImage)
            }
        }
    }

    private var selectAllSymbol: String {
        UninstallSelection.selectAllSymbol(filtered: filtered, selected: selected, protections: protections)
    }

    private func toggle(_ id: String) {
        guard !isUninstalling, !isPreparingDialog, !isLoading else { return }
        if selected.contains(id) { selected.remove(id) }
        else if duplicateBundleIdentifier != nil { selected = [id] }
        else { selected.insert(id) }
    }

    /// UX-11d: routes a row context-menu selection to its side effect. The menu contents
    /// live in `AppRowContextMenu`; this keeps the row a thin wiring layer over them.
    private func performRowAction(_ action: AppRowContextMenuAction, for app: ApplicationInfo) {
        switch action {
        case .toggleSelection:
            toggle(app.id)
        case .revealInFinder:
            NSWorkspace.shared.activateFileViewerSelecting([app.path])
        case .copyPath:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(AppRowContextMenu.pathToCopy(for: app), forType: .string)
        }
    }

    private func toggleAll() {
        guard duplicateBundleIdentifier == nil else { return }
        selected = UninstallSelection.togglingVisible(filtered, in: selected, protections: protections)
    }

    /// The review needs the selected apps' sizes, so opening it starts their measurement too.
    private func openReview() {
        measuresFootprints = true
        Task { await presentUninstallDialog() }
    }

    /// UX-13: freezes the confirmation targets (UX-01), then plans their home-folder
    /// leftovers via the coordinator so the sheet opens with the checkbox list ready. A second
    /// call while one is preparing returns at once.
    private func presentUninstallDialog() async {
        let targets = self.targets
        guard !targets.isEmpty, !isLoading, !isUninstalling, !isPreparingDialog else { return }
        isPreparingDialog = true
        defer { isPreparingDialog = false }
        pendingUninstallTargets = targets
        let copies = copyInventory.selecting(targets)
        pendingCopies = copies
        pendingScanIncomplete = scanFailed
        // Read together before any wait: a scan finishing during one would otherwise pair its
        // partial list with the earlier scan's "complete" flag.
        let installed = apps
        let applicationsIncomplete = applicationsSourceFailed
        pendingRoutes = await operations.routes(for: targets, copies: copies)
        // A blocked target is not attempted: it is neither asked to quit nor offers leftovers.
        let removable = UninstallQuitFlow.partition(targets: targets, routes: pendingRoutes).attempt
        pendingRunningStates = operations.runningStates(for: removable)
        let attempted = removable.filter { !copies.preservesData(for: $0) }
        let leftovers = await operations.scanLeftovers(for: attempted, installed: installed)
        pendingLeftoverGroups = leftovers.groups
        pendingLeftoverCatalogUnavailable = leftovers.catalogUnavailable
        pendingApplicationsIncomplete = applicationsIncomplete
        selectedLeftovers.removeAll()
        beginReview()
        showDialog = true
    }

    private func cancelUninstall() {
        showDialog = false
        pendingUninstallTargets = []
        pendingCopies = UninstallCopyPlan()
        pendingScanIncomplete = false
        pendingLeftoverGroups = []
        pendingLeftoverCatalogUnavailable = false
        pendingApplicationsIncomplete = false
        pendingRunningStates = [:]
        pendingRoutes = [:]
        selectedLeftovers = []
        endReview()
    }

    private func beginReview() {
        reviewOpened = UninstallReviewList(
            installed: pendingUninstallTargets, selected: Set(pendingUninstallTargets.map(\.id)), protections: [:],
            routes: pendingRoutes, runningStates: pendingRunningStates, copies: pendingCopies,
            leftoverGroups: pendingLeftoverGroups, selectedLeftovers: []
        )
        reviewRemoved = []
    }

    private func endReview() {
        reviewOpened = nil
        reviewRemoved = []
    }

    private var currentReview: UninstallReviewList? {
        reviewOpened?.replaying(reviewRemoved, ticked: selectedLeftovers)
    }

    /// Takes one app out of the open review: it leaves the selection and every frozen piece of the
    /// confirmation, with its leftovers. The leftover plan is not recomputed.
    private func removeFromReview(_ id: String) {
        guard reviewOpened != nil else { return }
        reviewRemoved.append(id)
        guard let review = currentReview else { return }
        pendingUninstallTargets = review.targets
        pendingRoutes = review.routes
        pendingRunningStates = review.runningStates
        pendingCopies = review.copies
        pendingLeftoverGroups = review.leftoverGroups
        selectedLeftovers = review.selectedLeftovers
        selected.remove(id)
    }

    private func answerForceQuit(_ choice: UninstallForceQuitChoice) {
        showForceQuit = false
        forceQuitAnswer?.resume(returning: choice)
        forceQuitAnswer = nil
    }

    private func askForceQuit(_ apps: [ApplicationInfo]) async -> UninstallForceQuitChoice {
        await withCheckedContinuation { continuation in
            forceQuitApps = apps
            forceQuitAnswer = continuation
            showForceQuit = true
        }
    }

    private func quitThenUninstall(
        targets: [ApplicationInfo],
        routes: [String: UninstallRouteDecision],
        zap: Bool,
        leftovers: [LeftoverGroup],
        copies: UninstallCopyPlan
    ) async {
        defer { operations.endQuitPhase() }
        guard let plan = await operations.runQuitPhase(targets: targets, routes: routes, copies: copies, askForceQuit: askForceQuit)
        else { return }
        await uninstall(
            targets: plan.remove, leftovers: leftovers, skipped: plan.skipped, reported: targets,
            options: UninstallRemovalOptions(zap: zap, copies: copies)
        )
    }

    private func confirmUninstall(zap: Bool) {
        guard !pendingUninstallTargets.isEmpty, operations.beginQuitPhase() else { return }
        let targets = pendingUninstallTargets
        let routes = pendingRoutes
        let copies = pendingCopies
        let leftovers = pendingLeftoverGroups.compactMap { group -> LeftoverGroup? in
            let consented = group.items.filter { selectedLeftovers.contains($0.url.path) }
            return consented.isEmpty ? nil : LeftoverGroup(app: group.app, items: consented)
        }
        showDialog = false
        pendingUninstallTargets = []
        pendingCopies = UninstallCopyPlan()
        pendingScanIncomplete = false
        pendingLeftoverGroups = []
        pendingLeftoverCatalogUnavailable = false
        pendingApplicationsIncomplete = false
        pendingRunningStates = [:]
        pendingRoutes = [:]
        selectedLeftovers = []
        endReview()
        Task {
            await quitThenUninstall(
                targets: targets, routes: routes, zap: zap,
                leftovers: leftovers, copies: copies
            )
        }
    }

    /// A refresh starts over: the last run's result goes as a whole, summary and rows together.
    private func refresh() async {
        result = nil
        banner = nil
        await scan()
    }

    private func scan() async {
        guard let scan = await operations.scan(using: model.brewService) else { return }
        apps = scan.apps
        protections = scan.protections
        copyInventory = scan.copies
        if let duplicateBundleIdentifier {
            duplicateReview = scan.copies.review(for: duplicateBundleIdentifier)
        } else if let preselection, let onReviewPreselectedCopies,
                  let id = scan.copies.duplicateGroup(for: preselection) {
            onReviewPreselectedCopies(id)
            return
        }
        selected = UninstallSelection.afterRefresh(
            selected, apps: appRows, protections: protections, scanComplete: !scan.scanFailed
        )
        if let preselection {
            selected = UninstallSelection.preselection(for: preselection, in: appRows, protections: protections)
            onPreselectionUsed()
        }
        scanFailed = scan.scanFailed
        applicationsSourceFailed = scan.failures.contains { $0.source == .applications }
        scanError = scan.failures.scanErrorMessage
    }

    /// - Parameter reported: every confirmed target, in confirmation order; each one ends in
    ///   exactly one result, whether removed, skipped before removal, or blocked.
    private func uninstall(
        targets: [ApplicationInfo],
        leftovers: [LeftoverGroup],
        skipped: [String: UninstallTargetResult],
        reported reportedApps: [ApplicationInfo],
        options: UninstallRemovalOptions
    ) async {
        let zap = options.zap
        guard !targets.isEmpty else {
            show(UninstallResultPresentation.report(
                results: skipped, apps: reportedApps,
                files: UninstallFilePlan(groups: leftovers, results: skipped).finished()
            ))
            announcer.announce(AnnouncementCopy.uninstallNothingRemoved())
            return
        }
        // REL-06 — `brew uninstall --cask` (with `--zap` it also deletes preferences and
        // Application Support) rewrites the Caskroom, and `UpgradeMutex` only covers upgrades.
        // Without a ticket a quit here ends the process between the Caskroom entry and the
        // bundle, which is the half-removed state the guard exists to prevent.
        let ticket = MutationGuard.shared.begin(trp("odinstalowanie %@ aplikacji", targets.count))
        defer { MutationGuard.shared.end(ticket) }

        banner = nil; result = nil
        onWegaState?(WegaState(pose: .sniff, line: tr("Aport! Zabieram to z dysku…")))

        let outcome = await operations.uninstall(
            targets: targets,
            zap: zap,
            leftovers: leftovers,
            skipped: skipped,
            copies: options.copies,
            using: model.brewService
        )
        inventory.markStale()
        let succeeded = Set(targets.map(\.id).filter { outcome.results[$0]?.isRemoved == true })
        selected.subtract(succeeded)
        await scan()

        let report = UninstallResultPresentation.report(
            results: outcome.results,
            apps: reportedApps,
            files: outcome.files,
            failedZapIDs: outcome.failedZapIDs
        )
        if !succeeded.isEmpty {
            onWegaState?(WegaState(pose: .happy, line: trf("Załatwione — %@ mniej na dysku.", "\(succeeded.count)")))
        }
        show(report)
        announcer.announce(succeeded.isEmpty
            ? AnnouncementCopy.uninstallNothingRemoved()
            : AnnouncementCopy.uninstallFinished(removed: succeeded.count))
    }

    /// The success banner names what was removed; everything else stays together in `result`.
    private func show(_ report: UninstallResultReport) {
        banner = report.banner
        result = report.hasDetails ? report : nil
    }
}

extension UninstallView {
    /// The band follows the list: Wega sniffs during the scan and is left out next to a failure.
    static func bandState(for listState: UninstallListState) -> ToolMiniBandState {
        switch listState {
        case .loading:    .scanning(progress: nil)
        case .scanFailed: .failed
        case .empty:      .empty
        case .populated:  .calm
        }
    }

    /// The sidebar's Wega steps aside whenever the screen draws its own or shows an error.
    static func hidesCompanion(_ state: ToolMiniBandState) -> Bool {
        state != .calm
    }

    /// The protection, a duplicate copy's location (REL-16), the last-opened day when known, the
    /// version and the source, which decides between `brew uninstall` and the Trash.
    fileprivate func rowDetail(_ app: ApplicationInfo, protectionReason: String?) -> String {
        var parts: [String] = []
        if let protectionReason { parts.append(protectionReason) }
        if showsLocation(app) { parts.append(app.locationLabel) }
        if let opened = inventory.activity[app.installation]?.lastOpenedAt {
            parts.append(trf("Otwarto %@", opened.formatted(date: .numeric, time: .omitted)))
        }
        if let version = app.version { parts.append(version) }
        parts.append(sourceText(app))
        return parts.joined(separator: " · ")
    }

    private func sourceText(_ app: ApplicationInfo) -> String {
        if protections[app.id] == .unknownInstallationSource { return tr("Nie ustalono źródła") }
        if let token = app.caskToken { return "brew · \(token)" }
        if app.isManagedByBrew { return "brew" }
        return app.isManagedByMas ? "mas" : "manual"
    }

    fileprivate func sizeText(_ app: ApplicationInfo) -> String? {
        (currentFootprints?[app.installation]?.totalBytes).map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
    }
}
