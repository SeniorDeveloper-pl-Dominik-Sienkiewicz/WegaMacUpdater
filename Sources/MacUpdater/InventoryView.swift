import SwiftUI
import MacUpdaterCore

enum InventorySourceFilter: String, CaseIterable {
    case all      = "Wszystkie"
    case brew     = "Brew"
    case appStore = "App Store"
    case manual   = "Ręcznie"
}

struct InventoryView: View {
    var onWegaState: ((WegaState) -> Void)?
    /// „Sprawdź aktualizacje” takes the user to Updates, where the scan shows and can be stopped.
    var onNavigate: ((SidebarSelection) -> Void)?
    var onReviewUninstall: ((URL) -> Void)?
    var initialSearch: String?
    @Bindable var session = InventorySession()
    @State private var tableWidth: CGFloat = 600
    var onInspect: (() -> Void)?

    private var search: String {
        get { session.search }
        nonmutating set { session.search = newValue }
    }
    private var filter: InventorySourceFilter {
        get { session.filter }
        nonmutating set { session.filter = newValue }
    }
    private var order: Order { session.order }
    private var sortAsc: Bool { session.sortAsc }
    private var needsCheckingOnly: Bool { session.needsCheckingOnly }
    private var largeUnusedOnly: Bool { session.largeUnusedOnly }

    @EnvironmentObject private var model: AppViewModel
    @EnvironmentObject private var scanStore: ScanStore
    @EnvironmentObject private var migration: MigrationStore
    @EnvironmentObject private var cleanup: CleanupStore
    @ObservedObject private var menuBar = MenuBarAgent.shared
    @ObservedObject private var policies = UpdatePolicyStore.shared

    @EnvironmentObject private var inventory: InventoryStore
    /// The „dziś”/„wczoraj” of „Odczytano …” moves at midnight, after wake and on a clock change.
    @ObservedObject private var clock = DayClock.shared
    @State private var bandCollapsed = false
    private var measuredRead: Date? { inventory.footprintMeasurement?.readAt }

    private var footprintScope: String {
        tr("Szacunek obejmuje aplikację oraz przypisane jej foldery Caches i Application Support.")
    }

    private var measurementRequest: Date? {
        (order.measuresDisk || largeUnusedOnly) && !isScanning && !apps.isEmpty ? inventory.lastReadAt : nil
    }

    private var currentFootprints: [InstallationIdentity: InventoryFootprint] {
        currentMeasurement?.sizes ?? [:]
    }

    private var measurementFailed: Bool {
        measurementRequest != nil && inventory.footprintFailureRead == measurementRequest
    }

    private var currentMeasurement: InventoryFootprintMeasurement? {
        measuredRead == inventory.lastReadAt ? inventory.footprintMeasurement : nil
    }

    /// UX-11f — set when a chosen export destination cannot be written; shown as a banner.
    @State private var exportError:  String?           = nil
    /// ⌘F and ⇧⌘F („Znajdź w spisie aplikacji”) focus the search field below.
    @FocusState private var searchFocused: Bool

    private var checksByPath: [InstallationIdentity: InstallationCheck] {
        InventoryCheckSource.checksByPath(scan: scanStore.installationChecks, scanCheckedAt: scanStore.lastCheck, background: menuBar.lastResult)
    }

    private func presentation(for app: ApplicationInfo, checks: [InstallationIdentity: InstallationCheck], now: Date) -> InventoryCheckPresentation {
        InventoryCheckPresentation(app: app, check: checks[app.installation], policies: policies.policiesMap, now: now)
    }

    /// What has finished since launch that changes the installed apps. The stores keep counting
    /// while the window is closed, so the next entry still sees what happened.
    private var changes: InventoryChangeStamp {
        InventoryChangeStamp.current(scan: scanStore, migration: migration, cleanup: cleanup, menuBar: menuBar)
    }

    private var apps: [ApplicationInfo] { inventory.apps }
    private var npmGlobals: [NpmGlobalPackage] { inventory.npmGlobals }
    private var isScanning: Bool { inventory.isScanning }
    private var errorMessage: String? { inventory.errorMessage }

    /// REL-16: bundle identifiers with more than one installation. The rows that
    /// carry them show where they live, so the user can tell the copies apart.
    private var ambiguousBundleIds: Set<String> {
        InstallationInventory.ambiguousBundleIdentifiers(apps)
    }

    private var brewCount:   Int { apps.filter(\.isManagedByBrew).count }

    /// ARCH-05d: liczone raz na render przez `content`, nie przy każdym odwołaniu ani w wierszu.
    ///
    /// To była własność wyliczana, a `body` sięgało po nią trzy razy — licznik w nagłówku,
    /// `ForEach` po indeksach i odczyt elementu w wierszu. Filtrowanie i sortowanie całego
    /// inwentarza biegło więc trzykrotnie na każdą klatkę, przy każdym wpisanym znaku w polu
    /// wyszukiwania.
    private func filtered(statuses: [InstallationIdentity: InstallationCheckStatus]) -> [ApplicationInfo] {
        let matching = apps
            .filter { app in
                switch filter {
                case .all:      true
                case .brew:     app.isManagedByBrew
                case .appStore: app.isManagedByMas
                case .manual:   !app.isManagedByBrew && !app.isManagedByMas
                }
            }
            .filter { app in
                guard !search.isEmpty else { return true }
                return app.name.localizedCaseInsensitiveContains(search)
                    || (app.bundleIdentifier?.localizedCaseInsensitiveContains(search) ?? false)
            }
        return order.sorted(matching, ascending: sortAsc, footprints: currentFootprints,
                            changes: currentMeasurement?.changes ?? [:], statuses: statuses)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            content(now: context.date)
        }
        .task(id: measurementRequest) {
            if let read = measurementRequest { await inventory.measureFootprints(for: read) }
        }
        .onGeometryChange(for: Bool.self) { ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height) } action: { bandCollapsed = $0 }
    }

    private func content(now: Date) -> some View {
        let checks = checksByPath
        let duplicates = ambiguousBundleIds
        let presentations = Dictionary(apps.map { ($0.installation, presentation(for: $0, checks: checks, now: now)) },
                                       uniquingKeysWith: { first, _ in first })
        let statuses = presentations.mapValues(\.status)
        let rows = filtered(statuses: statuses).filter { app in
            let needsChecking = !needsCheckingOnly || presentations[app.installation]?.needsAttention == true
            return needsChecking && (!largeUnusedOnly || inventory.activity[app.installation]?.isLargeAndUnused(
                bytes: currentFootprints[app.installation]?.totalBytes, now: now
            ) == true)
        }
        let outdated = statuses.values.filter { $0 == .updateAvailable }.count
        let empty = InventoryEmptyState.of(appCount: apps.count, rowCount: rows.count, isScanning: isScanning,
                                           hasError: errorMessage != nil, lastReadAt: inventory.lastReadAt)
        return VStack(spacing: 0) {
            band(outdated: outdated, empty: empty)
                .padding([.top, .horizontal], 16)
                .padding(.bottom, 12)

            HStack(spacing: 10) {
                WegaStatCard(label: tr("Razem"), value: apps.count, sublabel: tr("wszystkie"), color: .primary, active: filter == .all) { setFilter(.all) }
                WegaStatCard(label: tr("Nieaktualne"), value: outdated, sublabel: tr("do aktualizacji"), color: .wegaHoney, active: outdated > 0, onTap: nil)
                    .accessibilityLabel(trf("Nieaktualne: %@", "\(outdated)"))
                WegaStatCard(label: "Homebrew", value: brewCount, sublabel: tr("cask + formula"), color: .wegaHoney, active: filter == .brew) { setFilter(.brew) }
                WegaStatCard(label: "npm -g", value: npmGlobals.count, sublabel: "CLI", color: .wegaInfo, active: false, onTap: nil)
                    .accessibilityLabel(trf("Globalne pakiety npm: %@", "\(npmGlobals.count)"))
                    .help(trf("Globalne pakiety npm: %@", "\(npmGlobals.count)"))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            filterToolbar(rowCount: rows.count)

            if largeUnusedOnly {
                Text(tr("Ponad 1 GB i co najmniej 90 dni od ostatniego otwarcia według Spotlight."))
                    .font(.wega(.footnote))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            readLine(report: InventoryHealth(rows: presentations.values.map {
                ($0.status, CheckAge(lastSuccess: $0.check?.lastSuccessfulCheck, now: now))
            }))

            if let err = errorMessage {
                ErrorBanner(message: err).padding(.horizontal, 16).padding(.bottom, 8)
            }

            if let exportError {
                ErrorBanner(message: exportError).padding(.horizontal, 16).padding(.bottom, 8)
            }

            if order.measuresDisk {
                InventoryFootprintControls(order: $session.order, ascending: $session.sortAsc, measurement: currentMeasurement,
                                           measuring: measurementRequest != nil && measuredRead != measurementRequest,
                                           failed: measurementFailed,
                                           scope: footprintScope)
            }

            SortHeader(layout: $session.layout, width: tableWidth, footprintScope: footprintScope)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tableWidth = max(0, $0 - 44) }

            WegaCard(padded: false) {
                list(rows: rows, empty: empty, presentations: presentations, duplicates: duplicates)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)

            if !npmGlobals.isEmpty && !largeUnusedOnly {
                NpmGlobalsList(packages: npmGlobals)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }
        }
        .wegaCompanionHidden(Self.hidesCompanion(isScanning: isScanning, empty: empty))
        // UX-11c — native search (`.searchable`) in place of the hand-built toolbar field.
        // `.searchFocused` keeps UX-10's ⌘F able to move focus into it.
        .searchable(text: $session.search, prompt: tr("Szukaj po nazwie lub bundle ID…"))
        .searchFocused($searchFocused)
        // ⇧⌘F pressed from another destination navigates here first, so its request is
        // consumed on arrival rather than by `.onChange`.
        .receivesSearchFocusRequests(on: .inventory) { searchFocused = true }
        .task {
            scanStore.restoreLastScan()
            session.prepare(search: initialSearch)
            if let initialSearch { search = initialSearch; return }
            if inventory.needsRead(given: changes) { await scan() }
        }
    }

    /// "Sprawdź aktualizacje" is the screen's one scan button: the toolbar one is hidden here.
    private func band(outdated: Int, empty: InventoryEmptyState?) -> some View {
        let state: ToolMiniBandState = isScanning ? .scanning(progress: nil)
            : errorMessage != nil && apps.isEmpty ? .failed
            : empty == .nothingRead ? .empty : .calm
        let summary = isScanning ? tr("Czytam dane aplikacji…")
            : state == .failed ? errorMessage ?? ""
            : trf("%@ · %@ z Homebrew · %@ do aktualizacji", trp("%@ aplikacji", apps.count), "\(brewCount)", "\(outdated)")
        return ToolMiniBand(
            title: tr("Spis aplikacji"), summary: summary,
            action: ToolMiniBandAction(title: tr("Sprawdź aktualizacje")) { scanStore.startCheck(); onNavigate?(.updates(.all)) },
            state: state, isCollapsed: bandCollapsed
        )
        .disabled(!scanStore.canStartCheck)
    }

    /// The read time and "Odśwież spis" get a line of their own: beside the filters they would
    /// not fit the 740 pt detail column at the window's minimum width.
    private func readLine(report: InventoryHealth) -> some View {
        HStack(spacing: 10) {
            if let read = inventory.lastReadAt {
                let when = CheckedAtCopy.day(read, now: clock.now)
                Text(inventory.isStale(given: changes) ? trf("Odczytano %@ — spis mógł się zmienić", when) : trf("Odczytano %@", when))
                    .font(.wega(.subheadline))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            InventoryHealthButton(report: report)
            Button { Task { await scan() } } label: {
                Label(tr("Odśwież spis"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(WegaSecondaryButtonStyle())
            .controlSize(.small)
            .disabled(isScanning)
            .help(tr("Nie sprawdza nowych wersji"))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func list(rows: [ApplicationInfo], empty: InventoryEmptyState?,
                      presentations: [InstallationIdentity: InventoryCheckPresentation], duplicates: Set<String>) -> some View {
        if isScanning {
            Text(tr("Przeczesuję /Applications…"))
                .font(.wega(.callout))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else if largeUnusedOnly && !apps.isEmpty && measuredRead != inventory.lastReadAt {
            if measurementFailed {
                Text(tr("Pomiar nie powiódł się. Odśwież spis, aby spróbować ponownie.")).padding()
            } else {
                ProgressView(tr("Obliczanie rozmiarów aplikacji"))
                    .padding()
                    .frame(maxWidth: .infinity)
            }
        } else if let empty {
            emptyState(empty)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows, id: \.id) { app in
                        let presentation = presentations[app.installation] ?? InventoryCheckPresentation(app: app, check: nil, policies: [:])
                        InventoryRow(
                            app: app,
                            inspect: {
                                session.inspect(app)
                                onInspect?()
                            },
                            layout: session.layout,
                            width: tableWidth,
                            footprint: currentFootprints[app.installation],
                            change: currentMeasurement?.changes[app.installation],
                            showsLocation: app.bundleIdentifier.map(duplicates.contains) ?? false,
                            activity: inventory.activity[app.installation],
                            reviewUninstall: largeUnusedOnly && onReviewUninstall != nil ? { path in
                                onReviewUninstall?(path)
                            } : nil,
                            checkPresentation: presentation,
                            chip: InventoryStatusChip(presentation: presentation, board: scanStore.runBoard)
                        )
                        if app.id != rows.last?.id { Divider().opacity(0.3).padding(.leading, 48) }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 6)
            }
            .scrollPosition(id: $session.anchor, anchor: .top)
            .scrollEdgeEffectStyle(.soft, for: .top)
        }
    }

    private func filterToolbar(rowCount: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(InventorySourceFilter.allCases, id: \.self) { option in
                WegaPill(label: tr(option.rawValue), value: option, selection: $session.filter)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    WegaPill(label: tr("Wymaga sprawdzenia"), value: true, selection: toggling($session.needsCheckingOnly))
                    WegaPill(label: tr("Duże i dawno nieotwierane"), value: true, selection: toggling($session.largeUnusedOnly))
                }
                .fixedSize()
                Menu {
                    Toggle(tr("Wymaga sprawdzenia"), isOn: $session.needsCheckingOnly)
                    Toggle(tr("Duże i dawno nieotwierane"), isOn: $session.largeUnusedOnly)
                } label: {
                    Label(tr("Filtry aplikacji"), systemImage: needsCheckingOnly || largeUnusedOnly
                          ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                .menuStyle(.button)
                .controlSize(.small)
                .fixedSize()
            }
            .frame(idealWidth: 150, alignment: .leading)

            Spacer(minLength: 6)

            Text(trf("%@ z %@", "\(rowCount)", "\(apps.count)"))
                .font(.wega(.subheadline))
                .foregroundStyle(.tertiary)

            // UX-11f — the whole inventory (not the filtered view) exported as a
            // `brew bundle` manifest or a CSV.
            Menu {
                Button { export(.brewfile) } label: { Label("Brewfile…", systemImage: "mug") }
                Button { export(.csv) } label: { Label(tr("Inwentarz (CSV)…"), systemImage: "tablecells") }
            } label: {
                Label(tr("Eksportuj"), systemImage: "square.and.arrow.up")
            }
            .menuStyle(.button)
            .controlSize(.small)
            .fixedSize()
            .disabled(isScanning || (apps.isEmpty && npmGlobals.isEmpty))
            .help(tr("Zapisz spis aplikacji jako Brewfile lub CSV"))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func emptyState(_ state: InventoryEmptyState) -> some View {
        VStack(spacing: 12) {
            WegaHead(pose: state == .noMatches ? .sniff : .idle, size: 88)
                .accessibilityHidden(true)
            Text(state.message)
                .font(.wega(.body)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if state == .noMatches {
                Button(tr("Wyczyść filtry")) {
                    filter = .all
                    search = ""
                    session.needsCheckingOnly = false
                    session.largeUnusedOnly = false
                }
                .buttonStyle(WegaSecondaryButtonStyle())
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    /// Scanning, the band sniffs; any empty list draws a large head. Either way the sidebar's card
    /// steps aside, so the screen shows one Wega.
    static func hidesCompanion(isScanning: Bool, empty: InventoryEmptyState?) -> Bool {
        isScanning || empty != nil
    }

    private func setFilter(_ f: InventorySourceFilter) { filter = filter == f ? .all : f }

    /// A pill sets its value when pressed; the two extra filters are switches, so pressing the
    /// active one turns it off.
    private func toggling(_ flag: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { flag.wrappedValue }, set: { _ in flag.wrappedValue.toggle() })
    }

    /// UX-11f — the export formats offered by the toolbar menu. The pure text is built
    /// by `InventoryExport` in the core module; this view only picks a destination.
    private enum ExportFormat {
        case brewfile
        case csv

        func content(apps: [ApplicationInfo], npmGlobals: [NpmGlobalPackage]) -> String {
            switch self {
            case .brewfile: return InventoryExport.brewfile(apps: apps, npmGlobals: npmGlobals)
            case .csv:      return InventoryExport.csv(apps: apps, npmGlobals: npmGlobals)
            }
        }

        var defaultFileName: String {
            switch self {
            case .brewfile: return "Brewfile"
            case .csv:      return tr("inwentarz") + ".csv"
            }
        }
    }

    private func export(_ format: ExportFormat) {
        exportError = nil
        let content = format.content(apps: apps, npmGlobals: npmGlobals)

        let panel = NSSavePanel()
        panel.nameFieldStringValue = format.defaultFileName
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            exportError = trf("Nie udało się zapisać pliku: %@", error.localizedDescription)
        }
    }

    private func scan() async {
        await inventory.scan(model: model, changes: changes) { state in
            onWegaState?(state)
        }
    }
}

private struct NpmGlobalsList: View {
    let packages: [NpmGlobalPackage]

    var body: some View {
        WegaCard(padded: false) {
            WegaCardHeader(icon: "shippingbox", tint: Color.wegaInfo, title: tr("npm globalne"),
                           count: packages.count, note: tr("instalacje przez `npm i -g`"))

            ForEach(packages, id: \.name) { pkg in
                HStack(spacing: 12) {
                    Image(systemName: "terminal").foregroundStyle(.secondary).frame(width: 22)
                    Text(pkg.name)
                        .font(.wega(.callout, weight: .medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(pkg.installedVersion)
                        .font(.wega(.subheadline, monospaced: true))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                if pkg.name != packages.last?.name {
                    Divider().opacity(0.3).padding(.leading, 46)
                }
            }
        }
    }
}


/// One app on the shared family row: the name, a detail line with its source and last opening,
/// then the state chip, the measured size, the version and the row's own actions.
private struct InventoryRow: View {
    let app: ApplicationInfo
    let inspect: () -> Void
    let layout: InventoryLayout
    let width: CGFloat
    private var order: InventoryView.Order { layout.order }
    let footprint: InventoryFootprint?
    let change: InventoryFootprintChange?
    /// REL-16: only shown for an app installed in more than one place — an
    /// unambiguous row doesn't need its folder spelled out.
    var showsLocation: Bool = false
    let activity: InventoryAppActivity?
    let reviewUninstall: ((URL) -> Void)?
    let checkPresentation: InventoryCheckPresentation
    let chip: InventoryStatusChip

    /// The source is classified by the SAME `AppOrigin` the Updates window groups by, so the
    /// two windows can never disagree about an app's origin. The line also names what the
    /// list is sorted by when the row shows it nowhere else.
    private var detail: String {
        var parts: [String]
        switch AppOrigin.of(app) {
        case .brew:     parts = ["Homebrew"] + (app.caskToken.map { [$0] } ?? [])
        case .appStore: parts = ["App Store"]
        case .npm, .manual: parts = [tr("Ręcznie")]
        }
        if layout.showBundleID || order == .key(.bundleId) { parts.append(app.bundleIdentifier ?? "—") }
        if order == .key(.updateDate) {
            parts.append(trf("Aktualizacja %@", app.updateDate?.formatted(date: .numeric, time: .omitted) ?? "—"))
        }
        if showsLocation { parts.append(app.locationLabel) }
        parts.append(activity?.lastOpenedAt.map { trf("Otwarto %@", $0.formatted(date: .numeric, time: .omitted)) }
            ?? tr("Brak danych o otwarciu"))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        InventoryColumns(columns: layout.columns(width: width), showVersion: layout.showVersion) {
            Button(action: inspect) {
                WegaFamilyRow(icon: "app", title: app.name, detail: detail, appIcon: app.path)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, layout.density == .compact ? -3 : 2)
            .help(detail)
            .accessibilityHint(tr("Panel szczegółów"))
        } status: {
            InventoryCheckCell(presentation: checkPresentation, chip: chip)
        } version: {
            UpdateTableVersion(version: app.version)
        } actions: {
            if footprint != nil || order.measuresDisk {
                InventoryFootprintCell(footprint: footprint, change: change, showingGrowth: order == .key(.diskGrowth))
            }
            HStack(spacing: 6) {
                // UX-14: an app Wega has no known way to update can be reported to the catalog.
                // `.manual` provenance alone is not enough — a hand-installed app the catalog
                // already tracks has a source — so this is gated on `CatalogReporting`, not the badge.
                if !CatalogReporting.hasKnownUpdateSource(app, catalog: .shared) {
                    ReportAppButton(app: app)
                }
                if let reviewUninstall, let activity {
                    if let path = activity.uninstallReviewTarget(for: app) {
                        Button(tr("Odinstaluj…")) { reviewUninstall(path) }
                            .buttonStyle(.link)
                            .font(.wega(.footnote))
                            .accessibilityLabel(trf("Przejrzyj odinstalowanie %@", app.name))
                    } else if let protection = activity.protection {
                        Image(systemName: "lock")
                            .accessibilityLabel(UninstallProtectionPresentation.protectionReason(protection))
                            .help(UninstallProtectionPresentation.protectionReason(protection))
                    }
                }
            }
        }
    }
}
