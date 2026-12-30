import Combine
import SwiftUI
import MacUpdaterCore

/// The right-hand column: banners and the tab body. Wega's lines, the scan's freshness and
/// the notification question live in the sidebar's `WegaCompanionCard` (UX-15).
///
/// Extracted from the old `ContentArea`, minus the 44 pt strip that imitated a toolbar —
/// `.navigationTitle` and `.navigationSubtitle` carry its label and hint now.
struct DetailColumn: View {
    let selection: SidebarSelection
    @Binding var wegaState:         WegaState
    @Binding var updateBadge:       Int
    @Binding var updateActivity:    UpdateActivity
    @Binding var updateProgress:    UpgradeProgress?
    @Binding var logsInitialFilter: LogLevelFilter
    @Binding var logsErrorBadge:    Int
    /// The app bundle a Cleanup row hands to "Odinstaluj aplikacje"; cleared once that tab used it.
    @Binding var uninstallPreselection: URL?
    @Binding var duplicateReviewBundleIdentifier: String?
    @Binding var lastCheck:         Date?
    /// UX-15 — written here, where the scan is observed, and shown by the sidebar's card.
    @Binding var quip:              String?
    /// UXP-27 — whether the sidebar card's ball waits; see `holdsBall`.
    @Binding var wegaAttentionHeld: Bool
    /// Jedna Wega R2 — an empty or scanning tool screen already shows Wega, reported through
    /// `WegaCompanionHiddenKey`; the sidebar's card steps aside.
    @Binding var companionHidden:   Bool
    @Binding var securityBadge:     Int
    @Binding var appsBadge:         Int
    @Binding var cliBadge:          Int
    @Binding var rollbackBadge:     Int
    @Binding var brewInstalled:     Bool
    @Binding var showInspector:    Bool
    /// Whether this destination has a side panel now; „Narzędzia AI” has one only with a list.
    let inspectorOffered: Bool
    let onNavigate: (SidebarSelection) -> Void

    @EnvironmentObject private var scan: ScanStore
    @EnvironmentObject private var policies: UpdatePolicyStore
    @Environment(AIToolsStore.self) private var aiTools: AIToolsStore?
    @Environment(AIToolsSourcesStore.self) private var aiToolsSources: AIToolsSourcesStore?
    @Environment(AIToolsUpdateStore.self) private var aiToolsUpdates: AIToolsUpdateStore?
    @Environment(AIToolsChangeStore.self) private var aiToolsChanges: AIToolsChangeStore?
    @Environment(\.openSettings) private var openSettings

    /// Cancelled and replaced (never left to race) whenever a new quip starts, so a scan
    /// that finishes while the previous comment is still showing cannot clear it early or
    /// leave it stuck once the new sleep completes.
    @State private var quipTask: Task<Void, Never>?
    /// A confirmation or an error open on one of the screens below, reported through `WegaAttentionKey`.
    @State private var dialogOpen = false
    /// The same, from the inspector, which draws the list's update controls (Docker's confirmation too).
    @State private var inspectorDialogOpen = false
    /// ⌘F's query on Updates (UXP-35). `UpdatesSearchField` empties it when Updates goes off screen.
    @State private var inspectingQueue = false
    @State private var ruleContext: RuleSubject?
    @State private var inventorySession = InventorySession()
    @State private var selectedPlugin: AIToolsPluginID?
    @State private var selectedAIToolsEntry: String?
    /// The key „Pokaż aktualizację” last asked for; the panel says why there was no row to show.
    @State private var askedUpdateKey: String?
    @State private var refusedEditor: (action: AIToolsSourceAction, reason: String)?
    @State private var diagnostics: HistoryDiagnostics?
    @State private var inventorySearch: String?
    @State private var updatesSearch = ""

    private var holdsBall: Bool {
        WegaAttention.holdsBall(bannerVariant: scan.banner?.variant, isUpdating: scan.updating, dialogOpen: dialogOpen || inspectorDialogOpen)
    }

    /// `.inspector` is attached unconditionally so the detail column is not rebuilt on every
    /// destination change. Updates, Inventory and AI Tools share one native inspector.
    private var inspectorPresented: Binding<Bool> {
        Binding(
            get: { showInspector && inspectorOffered },
            set: { showInspector = $0; if !$0 { inspectingQueue = false } }
        )
    }

    var body: some View {
        // `NavigationSplitView` asks this root for the detail column's min/max constraints.
        // The scan states have very different intrinsic sizes; publishing those changes while
        // the native split view is resolving its children can create an AppKit constraint loop.
        // GeometryReader accepts the split view's proposal and keeps this boundary stable while
        // the content, safe-area insets, and toolbar update inside it.
        GeometryReader { _ in
            tabBody
                .environment(\.wegaUndoActive, scan.undoBusy != nil)
                // UXP-27 — read on the always-drawn tab body: the screens that report it come and go.
                .onPreferenceChange(WegaAttentionKey.self) { dialogOpen = $0 }
                .onPreferenceChange(WegaCompanionHiddenKey.self) { companionHidden = $0 }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) { banners }
        }
            .inspector(isPresented: inspectorPresented) {
                Group {
                    if selection == .inventory {
                        InventoryInspector(session: inventorySession, onUpdate: { key in
                            scan.inspectedKey = key
                            onNavigate(.updates(.all))
                        }, onRule: { ruleContext = $0 }, onReview: { path in
                            uninstallPreselection = path
                            onNavigate(.uninstall)
                        })
                    } else if selection == .aiTools {
                        if let aiToolsSources, case .source(let source) = aiToolsSources.page {
                            AIToolsSourceInspector(
                                source: source, page: aiToolsSources.readings[source]?.page(),
                                selection: selectedAIToolsEntry, note: missingUpdateReason(for:),
                                onAction: { perform($0, from: aiToolsSources) }
                            )
                        } else if let aiTools {
                            AIToolsDetailsPanel(store: aiTools, updates: updates(of: aiTools), selection: selectedPlugin)
                        }
                    } else {
                        UpdateInspector(scan: scan, filter: selection.filter ?? .all, queue: $inspectingQueue)
                    }
                }
                .inspectorColumnWidth(
                    min: WindowColumnLayout.inspectorMinWidth,
                    ideal: WindowColumnLayout.inspectorIdealWidth,
                    max: WindowColumnLayout.inspectorMaxWidth
                )
                .onPreferenceChange(WegaAttentionKey.self) { inspectorDialogOpen = $0 }
                .onDisappear { inspectorDialogOpen = false }
            }
            .environment(\.selectedRule, $ruleContext)
            .onChange(of: ruleContext) { _, subject in
                if subject != nil && selection != .rules { onNavigate(.rules) }
            }
            // UXP-09 — the sidebar names the run's "done/total"; stage changes inside one package
            // would re-render the root for nothing, so only a change of the pair gets through.
            .onReceive(scan.$upgradeProgress.removeDuplicates {
                $0?.completedUnits == $1?.completedUnits && $0?.totalUnits == $1?.totalUnits
            }) { updateProgress = $0 }
            .focusedSceneValue(\.stopUpdateAction, WegaMenuAction(
                isEnabled: scan.updating && !scan.updateInterruption.isRequested,
                run: { scan.cancelUpdate() }
            ))
            .focusedSceneValue(\.updateRunCommandState, UpdateRunCommandState(
                isUpdating: scan.updating, isStopping: scan.updateInterruption.isRequested
            ))
            .onReceive(scan.$inspectedKey) { key in
                guard key != nil else { return }
                inspectingQueue = false
                showInspector = true
            }
            .onChange(of: scan.status) { old, new in
                // A cancelled scan also lands on `.results` (ScanStore.bailIfCancelled), so the
                // status transition alone is not enough — only a finished scan earns a comment.
                guard old == .checking, new == .results, scan.progress == .finished else { return }
                quipTask?.cancel()
                quip = WegaCompanionPresentation.finishedQuip(updateCount: updateBadge, securityCount: securityBadge,
                                                                  scanComplete: scan.lastScanComplete)
                quipTask = Task {
                    try? await Task.sleep(for: .seconds(6))
                    guard !Task.isCancelled else { return }
                    quip = nil
                }
            }
            .onChange(of: selection) { previous, destination in
                if previous == .logs, diagnostics != nil {
                    diagnostics = nil
                    logsInitialFilter = .all
                }
                if previous == .rules { ruleContext = nil }
                if destination != .inventory { inventorySearch = nil }
                if destination != .uninstall { duplicateReviewBundleIdentifier = nil }
                scan.endCleanupSpaceReviewIfLeaving(from: previous, to: destination)
            }
            .onChange(of: holdsBall, initial: true) { _, held in wegaAttentionHeld = held }
    }

    /// F4 — Homebrew's absence is an invitation, not a wall. The card sits above the working UI
    /// rather than in front of it. It is scoped to this column so it cannot cut across the
    /// sidebar and toolbar glass.
    @ViewBuilder
    private var banners: some View {
        VStack(spacing: 0) {
            if !brewInstalled {
                BrewInviteCard {
                    let installed = BinaryLocator().locateBrew() != nil
                    brewInstalled = installed
                    if installed, !scan.updating {
                        scan.startCheck()
                    }
                }
            }
            if selection.tab == .update, scan.status == .results {
                ReadinessCard(hasUpdates: scan.updateCount.badgeCount > 0)
            }
        }
    }

    /// Where a banner's action takes the window, whichever screen raised the banner. „Zobacz w
    /// logach” opens Logs on errors only and clears their badge, because that is what the
    /// banner is pointing at.
    private func navigate(fromBanner tab: SidebarTab) {
        if tab == .logs { logsInitialFilter = .errorsOnly; logsErrorBadge = 0 }
        if tab == .cleanup { scan.setCleanupReturnDestination(from: selection) }
        onNavigate(SidebarSelection.forTab(tab))
    }

    private func updates(of plugins: AIToolsStore) -> AIToolsUpdateAccess? {
        aiToolsUpdates.map {
            AIToolsUpdateAccess(store: $0, rules: policies.entries, isCommandFound: plugins.isCommandFound)
        }
    }

    private func perform(_ action: AIToolsSourceAction, from sources: AIToolsSourcesStore) {
        switch action {
        case .showUpdate(let key):
            if let reason = AIToolsUpdateRow(key: key, in: scan).reason {
                askedUpdateKey = key
                LiveAccessibilityAnnouncer().announce(reason)
            } else {
                scan.showsRunSummary = false
                scan.inspectedKey = key
                onNavigate(.updates(.all))
            }
        case .showPlugin(let identity):
            selectedPlugin = .plugin(identity)
            sources.open(.plugins)
        case .openPage(let url):
            WorkspaceURLOpener().open(url)
        case .openInEditor(let editor, let extensionID):
            if let reason = AIToolsEditorOpener().open(editor, extensionID: extensionID) {
                refusedEditor = (action, reason)
                LiveAccessibilityAnnouncer().announce(reason)
            } else {
                refusedEditor = nil
            }
        case .change(let target):
            guard case .source(let source) = sources.page else { return }
            let entry = sources.readings[source]?.page().groups.lazy.flatMap(\.entries)
                .first { $0.action == action || $0.secondAction == action }
            aiToolsChanges?.prepare(.init(target: target, item: entry?.item, source: source))
        }
    }

    /// Asked again on every draw, so the text leaves once „Aktualizacje” has the row.
    private func missingUpdateReason(for action: AIToolsSourceAction) -> String? {
        if let refusedEditor, refusedEditor.action == action { return refusedEditor.reason }
        guard case .showUpdate(let key) = action, key == askedUpdateKey else { return nil }
        return AIToolsUpdateRow(key: key, in: scan).reason
    }

    // UpdateView stays mounted for the whole session (just hidden when another destination is
    // active) instead of being swapped in/out by the `switch`. A `switch` removes the inactive
    // view from the tree, which tears down its `@State` and orphans any in-flight `Task` — so a
    // running scan would vanish and its results reset on every tab change. Keeping it alive lets
    // the user launch a check, jump elsewhere while it keeps scanning in the background, and
    // come back to the same (still-running or finished) results. The other destinations own no
    // long-running work, so they stay mount-on-demand.
    //
    // This arrangement survived the NavigationSplitView rewrite deliberately. Replacing the
    // ZStack with a `switch` over `selection` reintroduces exactly that bug.
    @ViewBuilder
    private var tabBody: some View {
        ZStack {
            UpdateView(
                onWegaState:   { wegaState = $0 },
                onBadgeChange: { updateBadge = $0 },
                onNavigate:    navigate(fromBanner:),
                onErrorCount:  { logsErrorBadge = $0 },
                onActivity:    { updateActivity = $0 },
                onFooterInfo:  { lastCheck = $0; securityBadge = $1 },
                updateFilter:  selection.filter ?? .all,
                onCategoryCounts: { appsBadge = $0; cliBadge = $1 },
                onUndoableCount:  { rollbackBadge = $0 },
                onScopeChange:    { onNavigate(.updates($0)) },
                searchQuery: updatesSearch,
                onOpenInventoryMatch: { inventorySearch = $0; onNavigate(.inventory) },
                onShowQueue: { inspectingQueue = true; showInspector = true },
                wegaLine: quip ?? wegaState.line,
                professionalLine: quip == nil ? wegaState.professionalLine : nil
            )
            .opacity(selection.tab == .update ? 1 : 0)
            .allowsHitTesting(selection.tab == .update)
            .accessibilityHidden(selection.tab != .update)
            // None of the three above keeps keyboard focus out; this does, for the rows and the
            // controls only — the menu commands the view publishes stay live (final review M6).
            .environment(\.updatesOnScreen, selection.tab == .update)

            // Beside UpdateView, not on it: UpdateView stays mounted on every screen, and a field
            // on it would follow it into every screen's toolbar.
            if selection.tab == .update {
                UpdatesSearchField(search: $updatesSearch)
            }

            if selection.tab != .update {
                switch selection {
                case .updates:
                    EmptyView()   // shown by the always-mounted UpdateView above
                case .uninstall:
                    UninstallView(
                        onWegaState: { wegaState = $0 },
                        preselection: uninstallPreselection,
                        onPreselectionUsed: { uninstallPreselection = nil },
                        duplicateBundleIdentifier: duplicateReviewBundleIdentifier,
                        onEndDuplicateReview: { duplicateReviewBundleIdentifier = nil },
                        onReviewPreselectedCopies: { duplicateReviewBundleIdentifier = $0 }
                    )
                case .cleanup:
                    CleanupView(
                        onWegaState: { wegaState = $0 },
                        onUninstallApp: { bundle in
                            uninstallPreselection = bundle
                            onNavigate(.uninstall)
                        },
                        onReviewAppCopies: { bundleIdentifier in
                            uninstallPreselection = nil
                            duplicateReviewBundleIdentifier = bundleIdentifier
                            onNavigate(.uninstall)
                        }
                    )
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if let review = scan.cleanupSpaceReview {
                            CleanupSpaceRecheckCard(review: review) {
                                Task { await scan.recheckCleanupSpace(review.id) }
                            }
                        }
                    }
                    .toolbar {
                        if let review = scan.cleanupSpaceReview {
                            ToolbarItem {
                                Button { onNavigate(.updates(review.returnFilter)) } label: {
                                    Label(tr("Wróć do aktualizacji"), systemImage: "arrow.backward")
                                }
                                .labelStyle(.titleAndIcon)
                            }
                        }
                    }
                case .migration:
                    MigrationView(onWegaState: { wegaState = $0 }, onNavigate: navigate(fromBanner:))
                case .inventory:
                    InventoryView(onWegaState: { wegaState = $0 }, onNavigate: onNavigate, onReviewUninstall: { path in
                        uninstallPreselection = path
                        duplicateReviewBundleIdentifier = nil
                        onNavigate(.uninstall)
                    }, initialSearch: inventorySearch, session: inventorySession, onInspect: {
                        showInspector = true
                    })
                case .aiTools:
                    if let aiTools, let aiToolsSources {
                        AIToolsSourceSection(
                            plugins: aiTools,
                            sources: aiToolsSources,
                            updates: updates(of: aiTools),
                            changes: aiToolsChanges,
                            pluginSelection: $selectedPlugin.opening($showInspector),
                            entrySelection: $selectedAIToolsEntry.opening($showInspector),
                            onRefresh: { aiTools.refreshCatalog($0) },
                            onStop: { aiTools.stopRefresh() },
                            onOpenSettings: { SettingsRoute.shared.open(.aiTools, with: openSettings) }
                        )
                    }
                case .rules:
                    RuleCenterView(context: $ruleContext)
                case .schedule:
                    ScheduleView()
                case .history:
                    UpdateHistoryView(onNavigate: navigate(fromBanner:), onDiagnostics: { context in
                        diagnostics = context
                        navigate(fromBanner: .logs)
                    }, aiToolsJournal: aiToolsUpdates == nil ? nil : AIToolsUpdateStore.journal)
                case .rollback:
                    RollbackView(onNavigate: navigate(fromBanner:))
                case .sources:
                    SourceStatusView(onNavigate: onNavigate)
                case .logs:
                    LogsView(onWegaState: { wegaState = $0 }, initialFilter: logsInitialFilter,
                             context: diagnostics, onReturn: diagnostics == nil ? nil : { onNavigate(.history) })
                        .id(logsInitialFilter)
                }
            }
        }
    }
}

/// The side panel of „Narzędzia AI”, with the chip of the row and the button of the catalog card.
struct AIToolsDetailsPanel: View {
    let store: AIToolsStore
    let updates: AIToolsUpdateAccess?
    let selection: AIToolsPluginID?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let result = store.result {
                AIToolsInspector(
                    result: result, isCurrent: store.age == .current, selection: selection, now: context.date,
                    chip: { AIToolsChip($0.comparison) },
                    updateArea: { updateArea($0) },
                    refreshArea: { refreshArea($0, now: context.date) }
                )
            }
        }
        .frame(maxHeight: .infinity, alignment: selection == nil ? .center : .top)
    }

    @ViewBuilder private func updateArea(_ plugin: AIToolsPlugin) -> some View {
        if let updates {
            AIToolsUpdateButton(plugin: plugin, updates: updates)
            if case .plugin(let identity) = plugin.id {
                AIToolsRuleMenu(
                    item: .plugin(identity, of: .claudeCode),
                    installed: AIToolsInstalledFacts(version: plugin.installedVersion, gitCommitSha: plugin.installedRevision),
                    offered: plugin.evidence.offered
                )
            }
        }
    }

    private func refreshArea(_ catalog: AIToolsCatalog, now: Date) -> some View {
        let control = AIToolsCatalogText.control(for: catalog, in: store.refreshContext, now: now)
        return VStack(alignment: .leading, spacing: 6) {
            AIToolsRefreshButton(catalog: catalog, control: control,
                                 onRefresh: { store.refreshCatalog($0) }, onStop: { store.stopRefresh() })
            Text(control.text)
                .font(.wega(.caption))
                .foregroundStyle(control.isProblem ? AnyShapeStyle(Color.wegaDanger) : AnyShapeStyle(.secondary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Binding {
    /// The same choice, which also opens `panel`: on every click, so a closed panel comes back for
    /// the row already chosen. A row that is gone only leaves the choice.
    func opening<Choice>(_ panel: Binding<Bool>) -> Self where Value == Choice? {
        Binding {
            wrappedValue
        } set: { choice in
            wrappedValue = choice
            if choice != nil { panel.wrappedValue = true }
        }
    }
}
