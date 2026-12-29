import SwiftUI
import MacUpdaterCore

// MARK: - Tab definition

/// The coarse destination, still spoken by `WegaState.forTab(_:)` and `UpdateView.onNavigate`.
/// `SidebarSelection` is the finer navigation coordinate the window actually selects on, and it
/// owns the sidebar's own `label` and `systemImage`; only `hint` is still read from here, via
/// `SidebarSelection.hint`.
enum SidebarTab: String, Identifiable {
    case update    = "update"
    case history   = "history"
    case rollback  = "rollback"
    case uninstall = "uninstall"
    case cleanup   = "cleanup"
    case migration = "migration"
    case inventory = "inventory"
    case aiTools   = "aiTools"
    case rules     = "rules"
    case schedule  = "schedule"
    case sources   = "sources"
    case logs      = "logs"

    var id: String { rawValue }
    var supportsInspector: Bool { self == .update || self == .inventory || self == .aiTools }

    /// The screens with a `.searchable` field of their own, which ⌘F focuses — on Updates the one
    /// `UpdatesSearchField` carries. Elsewhere ⌘F is greyed out rather than taking the user
    /// somewhere they did not ask to go.
    var hasSearchField: Bool {
        switch self {
        case .update, .logs, .uninstall, .inventory, .cleanup: return true
        case .sources, .rules, .schedule, .history, .rollback, .migration, .aiTools: return false
        }
    }

    var hint: String {
        switch self {
        case .update:    return tr("Co do odświeżenia")
        case .rules:     return tr("Widoczność i zgody")
        case .schedule:  return tr("Częstotliwość kontroli")
        case .history:   return tr("Ostatnie zmiany aplikacji")
        case .rollback:  return tr("Co da się cofnąć")
        case .uninstall: return tr("Usuń aplikacje")
        case .cleanup:   return tr("Duplikaty i pozostałości")
        case .migration: return tr("Przenieś do Homebrew")
        case .inventory: return tr("Pełny obchód")
        case .aiTools:   return tr("Pluginy, skille, serwery i modele")
        case .sources:   return tr("Stan źródeł")
        case .logs:      return tr("Co się działo")
        }
    }
}

/// Live state of the Updates tab, surfaced on its sidebar icon: the icon spins while a
/// scan/upgrade runs, turns green when it finishes cleanly, red when a source failed.
enum UpdateActivity: Equatable {
    case idle, scanning, updating, success, error

    /// The two states that keep working in the background and so spin the sidebar icon.
    var spinsContinuously: Bool { self == .scanning || self == .updating }
}

// MARK: - AI Tools in the window

/// What the window's root needs to know about „Narzędzia AI”. It gets these values instead of the
/// store, because observing one would re-evaluate the whole split view on every change.
struct AIToolsWindowFacts: Equatable {
    var isVisible = false
    var newerPlugins = 0
    var hasList = false

    /// The number for the sidebar; `nil` while the section is hidden.
    var sidebarCount: Int? { isVisible ? newerPlugins : nil }
}

extension AIToolsWindowFacts {
    @MainActor
    init(_ store: AIToolsStore) {
        self.init(isVisible: store.isSectionVisible, newerPlugins: store.newerCount, hasList: store.hasList)
    }

    /// With the other sources: they keep the section visible without Claude Code, and the side
    /// panel belongs to the open page.
    @MainActor
    init(_ store: AIToolsStore, sources: AIToolsSourcesStore, rules: [String: UpdatePolicyEntry] = [:]) {
        self.init(isVisible: sources.isSectionVisible, newerPlugins: store.newerCount(after: rules), hasList: sources.hasRows)
    }
}

/// Takes the window off a section that is hidden or becomes hidden. The selection is stored, and a
/// notification or an earlier launch can have written it, so the check also covers the first frame.
struct HiddenSectionRedirect: ViewModifier {
    @Binding var selection: SidebarSelection
    let aiToolsVisible: Bool

    func body(content: Content) -> some View {
        let reachable = selection.reachable(aiToolsVisible: aiToolsVisible)
        // Compared, not the new value: a hidden section asked for from the first screen leaves
        // the reachable one as it was.
        content.onChange(of: selection != reachable, initial: true) { _, isHidden in
            if isHidden { selection = reachable }
        }
    }
}

// MARK: - Root view

struct ContentView: View {
    /// Presenting a native inspector during the window's first layout pass can make AppKit
    /// recursively invalidate `NavigationSplitView` constraints and abort the process.
    static let showsInspectorAtLaunch = false

    /// Persisted so a language switch (which re-keys the view tree) doesn't bounce the user off
    /// their current destination — and the last one is restored on next launch.
    @AppStorage(SidebarSelection.storageKey) private var selection: SidebarSelection = .initial
    /// The pre-macOS-26 key. Read once by `migrateLegacyTab()`, then cleared.
    @AppStorage("wega.activeTab") private var legacyTab: String = ""

    /// Drives the toolbar's globe menu. Injected at the scene root (`MacUpdaterApp.swift`),
    /// which also re-keys this tree on change — so the switch takes effect everywhere at once.
    @Environment(LocalizationManager.self) private var localization
    @Environment(\.openWindow) private var openWindow

    @State private var wegaState:         WegaState       = .forTab(.update)
    @State private var updateBadge:       Int             = 0
    @State private var logsInitialFilter: LogLevelFilter  = .all
    @State private var logsErrorBadge:    Int             = 0
    @State private var uninstallPreselection: URL?        = nil
    @State private var duplicateReviewBundleIdentifier: String?
    @State private var updateActivity:    UpdateActivity  = .idle
    @State private var updateProgress:    UpgradeProgress?
    /// F4 — informational, not a gate: drives the "install Homebrew" invitation card.
    @State private var brewInstalled: Bool
    @State private var lastCheck:     Date? = nil
    /// UX-15 — Wega's comment on a scan that just finished: set by `DetailColumn`, which
    /// observes the scan, and shown by the sidebar's card.
    @State private var quip:          String? = nil
    /// UXP-27 — whether the ball waits: set by `DetailColumn`, which sees the banners, the run
    /// and the open dialogs, and read by the sidebar's card.
    @State private var wegaAttentionHeld = false
    /// Jedna Wega R2 — whether a tool screen already shows Wega: set by `DetailColumn` and read
    /// by the sidebar's card, which then keeps its place without being drawn.
    @State private var companionHidden = false
    @State private var portraitLocation = WegaPortraitLocation.none
    @State private var securityBadge: Int   = 0
    @State private var appsBadge:     Int   = 0
    @State private var cliBadge:      Int   = 0
    /// LT-01 — how many updates still have a retained snapshot. Fed by `UpdateView`'s sink
    /// rather than read off `ScanStore` here: observing the store from the window's root
    /// would re-evaluate this body on every publish during a scan, and this split view is
    /// deliberately kept still (see the fixed sidebar width below).
    @State private var rollbackBadge: Int   = 0
    /// Owned by `WegaMacUpdaterApp`, above `.id(localization.language)`, so switching language
    /// re-keys this view without closing a panel the user deliberately opened. Not `@AppStorage`:
    /// a persisted `true` would present the inspector during first layout — see
    /// `showsInspectorAtLaunch`.
    @Binding private var showInspector: Bool
    private let aiTools: AIToolsWindowFacts

    init(showInspector: Binding<Bool>, aiTools: AIToolsWindowFacts = AIToolsWindowFacts()) {
        _showInspector = showInspector
        self.aiTools = aiTools
        _brewInstalled = State(initialValue: BinaryLocator().locateBrew() != nil)
    }

    @State private var columns = WindowColumnLayout()
    @State private var compactWindow = false

    /// What the detail column shows: never a hidden section, not even in the frame before
    /// `HiddenSectionRedirect` has corrected the stored selection.
    private var destination: SidebarSelection { selection.reachable(aiToolsVisible: aiTools.isVisible) }

    private var inspectorOffered: Bool { destination.offersInspector(aiToolsHasList: aiTools.hasList) }
    private var inspectorVisible: Bool { showInspector && inspectorOffered }

    var body: some View {
        NavigationSplitView(columnVisibility: Binding(
            get: { columns.visibility },
            set: { columns.userSelected($0) }
        )) {
            SidebarList(
                selection:      $selection,
                appsBadge:      appsBadge,
                cliBadge:       cliBadge,
                securityBadge:  securityBadge,
                logsErrorBadge: logsErrorBadge,
                rollbackBadge:  rollbackBadge,
                newerPlugins:   aiTools.sidebarCount,
                updateActivity: updateActivity,
                updateProgress: updateProgress,
                wegaState:      wegaState,
                lastCheck:      lastCheck,
                quip:           quip,
                wegaAttentionHeld: wegaAttentionHeld,
                companionHidden: companionHidden
            )
            // Fixed, not a range: with a min/ideal/max the split view re-solved the sidebar
            // width against the detail column's changing content and shifted it left during a
            // scan, clipping the section headers. A single value pins it so the sidebar looks
            // identical whatever the detail shows.
            .navigationSplitViewColumnWidth(WindowColumnLayout.sidebarWidth)
        } detail: {
            DetailColumn(
                selection:         destination,
                wegaState:         $wegaState,
                updateBadge:       $updateBadge,
                updateActivity:    $updateActivity,
                updateProgress:    $updateProgress,
                logsInitialFilter: $logsInitialFilter,
                logsErrorBadge:    $logsErrorBadge,
                uninstallPreselection: $uninstallPreselection,
                duplicateReviewBundleIdentifier: $duplicateReviewBundleIdentifier,
                lastCheck:         $lastCheck,
                quip:              $quip,
                wegaAttentionHeld: $wegaAttentionHeld,
                companionHidden:   $companionHidden,
                securityBadge:     $securityBadge,
                appsBadge:         $appsBadge,
                cliBadge:          $cliBadge,
                rollbackBadge:     $rollbackBadge,
                brewInstalled:     $brewInstalled,
                showInspector:     $showInspector,
                inspectorOffered:  inspectorOffered,
                onNavigate:        { selection = $0 }
            )
            .navigationTitle(destination.label)
            .navigationSubtitle(destination.hint)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        @Bindable var localization = localization
                        Picker(tr("Język interfejsu"), selection: $localization.language) {
                            ForEach(AppLanguage.allCases) { lang in
                                Text("\(lang.flag)  \(lang.displayName)").tag(lang)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Image(systemName: "globe")
                    }
                    .help(tr("Język interfejsu"))
                    .accessibilityLabel(tr("Język interfejsu"))
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showInspector.toggle() } label: {
                        Image(systemName: "sidebar.trailing")
                    }
                    .help(tr("Panel szczegółów"))
                    .accessibilityLabel(tr("Panel szczegółów"))
                    .disabled(!selection.tab.supportsInspector)
                    .disabled(!inspectorOffered)
                    // UX-16 — hidden outside inspector destinations. Faded rather than removed so
                    // the toolbar item keeps its width: a toolbar whose geometry changes can
                    // invalidate the window's safe area (`ScanControlLayoutTests` replays that crash).
                    .opacity(selection.tab.supportsInspector ? 1 : 0)
                    .accessibilityHidden(!selection.tab.supportsInspector)
                }
            }
        }
        // Deliberately no `.background(...)`. An opaque window background would leave every
        // glass surface beneath it refracting a solid rectangle, and the material would vanish.
        .frame(minWidth: WegaLayout.windowMinWidth, minHeight: WegaLayout.windowMinHeight)
        // Measure the whole window so collapsing a column cannot change the measured breakpoint.
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width < WindowColumnLayout.threeColumnWidth
        } action: { compact in
            compactWindow = compact
            columns.adapt(compact: compact, inspectorVisible: inspectorVisible)
        }
        .onChange(of: inspectorVisible) { _, visible in
            columns.adapt(compact: compactWindow, inspectorVisible: visible)
        }
        // UXP-23 — ⌥⌘I, under the toolbar button's own gate.
        .focusedSceneValue(\.toggleInspectorAction, WegaMenuAction(isEnabled: selection.tab.supportsInspector && inspectorOffered, run: { showInspector.toggle() }))
        .onChange(of: selection) { _, new in wegaState = .forTab(new.tab) }
        .task { migrateLegacyTab() }
        .onPreferenceChange(WegaDetailPortraitKey.self) { portraitLocation = $0 }
        .environment(\.wegaPortraitLocation, portraitLocation)
        .modifier(HiddenSectionRedirect(selection: $selection, aiToolsVisible: aiTools.isVisible))
        .modifier(CommandPalettePresenter(selection: $selection, aiToolsVisible: aiTools.isVisible))
        .modifier(GuidePresenter(attentionHeld: wegaAttentionHeld))
        // I1 — a second registration beside `MenuBarLabel`'s, so a notification click can
        // reopen a closed window even if the menu-bar label never appeared.
        .onAppear { NotificationRouter.shared.openMainWindow = { openWindow(id: "main") } }
    }

    /// One-shot migration off `wega.activeTab`, which stored only the tab and never the Updates
    /// filter — so `update` restores the unfiltered list. Unknown or absent values fall through
    /// to the `@AppStorage` default.
    private func migrateLegacyTab() {
        guard !legacyTab.isEmpty else { return }
        if let migrated = SidebarSelection.migrating(legacyTab: legacyTab) {
            selection = migrated
        }
        legacyTab = ""
    }
}
