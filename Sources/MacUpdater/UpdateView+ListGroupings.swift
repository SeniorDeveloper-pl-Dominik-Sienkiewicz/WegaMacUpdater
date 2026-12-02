import SwiftUI
import MacUpdaterCore

// MARK: - List groupings (UX-18)

extension UpdateView {
    /// The list grouped by package manager and install origin — the grouping the Inventory
    /// window shares, one choice away in the "Grupuj" menu (UX-18).
    @ViewBuilder
    var sourceGroupedSections: some View {
        let formulae = visibleItems.filter { $0.kind == .formula }
        let casks    = visibleItems.filter { $0.kind == .cask }
        let store    = visibleItems.filter { $0.kind == .appStore }
        let npmPkgs  = visibleItems.filter { $0.kind == .npm }
        if !formulae.isEmpty && updateFilter.allowsCli {
            UpdateSection(
                title: tr("Narzędzia Homebrew"), subtitle: tr("narzędzia CLI"), tint: .wegaInfo,
                items: formulae,
                rollbackCaption: Self.rollbackCaption(for: .formula),
                selected: $scan.selected, inspectedKey: scan.inspectedKey,
                onIgnore: scan.ignoreItem, onPin: requestPin, onSkip: scan.skipItem,
                onInspect: { scan.inspectedKey = $0.key }
            )
        }
        if !casks.isEmpty && updateFilter.allowsApps {
            UpdateSection(
                title: tr("Aplikacje Homebrew"), subtitle: tr("aplikacje .app"), tint: .wegaLavender,
                items: casks, iconPaths: scan.caskIconPaths, rollbackProtection: scan.caskProtection,
                selected: $scan.selected, inspectedKey: scan.inspectedKey,
                onIgnore: scan.ignoreItem, onPin: requestPin, onSkip: scan.skipItem,
                onInspect: { scan.inspectedKey = $0.key }
            )
            caskTransparencyNote(casks: casks)
        }
        if !store.isEmpty && updateFilter.allowsApps {
            UpdateSection(
                title: tr("Mac App Store"), subtitle: tr("via mas-cli"), tint: .wegaLavender,
                items: store,
                rollbackCaption: Self.rollbackCaption(for: .appStore),
                selected: $scan.selected, inspectedKey: scan.inspectedKey,
                onIgnore: scan.ignoreItem, onPin: requestPin, onSkip: scan.skipItem,
                onInspect: { scan.inspectedKey = $0.key }
            )
        }
        if !npmPkgs.isEmpty && updateFilter.allowsCli {
            UpdateSection(
                title: tr("npm globalne"), subtitle: tr("pakiety -g"), tint: .wegaInfo,
                items: npmPkgs,
                rollbackCaption: Self.rollbackCaption(for: .npm),
                selected: $scan.selected, inspectedKey: scan.inspectedKey,
                onIgnore: scan.ignoreItem, onPin: requestPin, onSkip: scan.skipItem,
                onInspect: { scan.inspectedKey = $0.key }
            )
        }
        // Group manual updates by INSTALL ORIGIN (same axis the Inventory
        // window labels), not by update source. A self-updating Homebrew
        // cask (Postman, ChatGPT…) stays under "Aplikacje Homebrew" so
        // both windows agree it's Brew — only genuinely non-package-manager
        // apps land under "Ręcznie zainstalowane".
        let dockerManual = visibleManual.filter { DockerDesktopUpdatePolicy.isDocker($0) }
        let visibleDocker = updateFilter.isSecurityOnly ? dockerManual.filter(scan.isSecurityApp) : dockerManual
        if !visibleDocker.isEmpty && updateFilter != .cli {
            ManualUpdateSection(
                items: visibleDocker, busyToken: scan.manualBusy,
                onInstall: { token in Task { await scan.installManual(token: token) } },
                title: "Docker Desktop", tint: .wegaToffee,
                subtitle: tr("aktualizator producenta"),
                caption: tr("Domyślnie użyj aktualizatora Docker Desktop. Homebrew wymaga osobnego potwierdzenia i bezpiecznego zatrzymania."),
                inspectedKey: scan.inspectedKey, onIgnore: scan.ignoreManual,
                onPin: requestPinManual, onSkip: scan.skipManual,
                onInspect: { scan.inspectedKey = "m:" + $0.path.path }
            )
        }
        if updateFilter == .all || updateFilter == .apps {
            ForEach(scan.unresolvedDockerItems) { item in
                UnresolvedDockerUpdateRow(item: item) { scan.inspectedKey = item.key }
            }
        }
        let serviceManual = visibleManual.filter { ServiceVendorUpdatePolicy.profile(for: $0) != nil }
        let visibleServices = updateFilter.isSecurityOnly ? serviceManual.filter(scan.isSecurityApp) : serviceManual
        if !visibleServices.isEmpty && updateFilter != .cli {
            ManualUpdateSection(
                items: visibleServices, busyToken: scan.manualBusy,
                onInstall: { token in Task { await scan.installManual(token: token) } },
                title: tr("Usługi aktualizowane przez producenta"), tint: .wegaToffee,
                subtitle: tr("aktualizator producenta"),
                caption: tr("Homebrew wskazuje wersję pakietu. Aktualizację wykonaj w aplikacji, zgodnie z polityką administratora."),
                inspectedKey: scan.inspectedKey, onIgnore: scan.ignoreManual,
                onPin: requestPinManual, onSkip: scan.skipManual,
                onInspect: { scan.inspectedKey = "m:" + $0.path.path }
            )
        }
        if updateFilter == .all || updateFilter == .apps {
            ForEach(scan.unresolvedServiceItems) { item in
                UnresolvedServiceUpdateRow(item: item) { scan.inspectedKey = item.key }
            }
        }
        queuedCaskSection(scan.queueableCaskReplacements(for: updateFilter))
        let manualGroups = UpdatePlanner.groupManual(scan.externalManualUpdates.filter {
            !DockerDesktopUpdatePolicy.isDocker($0) && ServiceVendorUpdatePolicy.profile(for: $0) == nil
        })
        let brewManual = updateFilter.isSecurityOnly ? manualGroups.brew.filter(scan.isSecurityApp) : manualGroups.brew
        if !brewManual.isEmpty && updateFilter != .cli {
            ManualUpdateSection(
                items: brewManual,
                busyToken: scan.manualBusy,
                onInstall: { token in Task { await scan.installManual(token: token) } },
                title: tr("Aplikacje Homebrew"),
                tint: .wegaToffee,
                subtitle: tr("samoaktualizujące się"),
                caption: tr("Homebrew nie pilnuje wersji tych aplikacji (auto_updates) — robią to same. Wega sprawdza je u źródła."),
                inspectedKey: scan.inspectedKey,
                onIgnore: scan.ignoreManual,
                onPin: requestPinManual,
                onSkip: scan.skipManual,
                onInspect: { scan.inspectedKey = "m:" + $0.path.path }
            )
        }
        let manualOnly = updateFilter.isSecurityOnly ? manualGroups.manual.filter(scan.isSecurityApp) : manualGroups.manual
        if !manualOnly.isEmpty && updateFilter != .cli {
            ManualUpdateSection(
                items: manualOnly,
                busyToken: scan.manualBusy,
                onInstall: { token in Task { await scan.installManual(token: token) } },
                title: tr("Ręcznie zainstalowane"),
                tint: .wegaToffee,
                caption: tr("Bez automatycznego cofnięcia — poprzednią wersję pobierzesz od producenta."),
                inspectedKey: scan.inspectedKey,
                onIgnore: scan.ignoreManual,
                onPin: requestPinManual,
                onSkip: scan.skipManual,
                onInspect: { scan.inspectedKey = "m:" + $0.path.path }
            )
        }
    }

    @ViewBuilder
    private func queuedCaskSection(_ replacements: [QueuedCaskReplacement]) -> some View {
        if !replacements.isEmpty {
            ManualUpdateSection(
                items: replacements.map(\.app), busyToken: scan.manualBusy,
                onInstall: { token in Task { await scan.installManual(token: token) } },
                title: tr("Aktualizacje przez Homebrew"), tint: .wegaLavender,
                inspectedKey: scan.inspectedKey, onIgnore: scan.ignoreManual,
                onPin: requestPinManual, onSkip: scan.skipManual,
                onInspect: { scan.inspectedKey = QueuedCaskReplacement.key(for: $0) }
            )
        }
    }

    /// UX-18 — the list grouped by what the user does next: possible security fixes, then the
    /// apps and the tools Wega updates in a batch, then what the vendor or the user finishes.
    /// A card here mixes sources, so each row names its own source and rollback limit.
    @ViewBuilder
    var urgencyGroupedSections: some View {
        let replacements = scan.queueableCaskReplacements(for: updateFilter).filter { !scan.isSecurityApp($0.app) }
        let replacementKeys = Set(replacements.map(\.key))
        let handOffsAndSecurity = visibleManual.filter { !replacementKeys.contains(QueuedCaskReplacement.key(for: $0)) }
        let groups = UrgencyGroups.make(
            items: visibleItems, manual: handOffsAndSecurity, filter: updateFilter, isSecurity: scan.isSecurityApp
        )
        if !groups.security.isEmpty {
            ManualUpdateSection(
                items: groups.security, busyToken: scan.manualBusy,
                onInstall: { token in Task { await scan.installManual(token: token) } },
                title: tr("Możliwe poprawki bezpieczeństwa"),
                tint: .wegaDanger, ordinal: groups.ordinal(of: .security),
                caption: tr("Wega rozpoznała je po notatkach wydania. Szczegóły są w inspektorze."),
                inspectedKey: scan.inspectedKey, onIgnore: scan.ignoreManual,
                onPin: requestPinManual, onSkip: scan.skipManual,
                onInspect: { scan.inspectedKey = "m:" + $0.path.path }
            )
        }
        if !groups.apps.isEmpty {
            UpdateSection(
                title: tr("Aplikacje"), tint: .wegaLavender, ordinal: groups.ordinal(of: .apps),
                items: groups.apps, iconPaths: scan.caskIconPaths, rollbackProtection: scan.caskProtection,
                showsSource: true,
                selected: $scan.selected, inspectedKey: scan.inspectedKey,
                onIgnore: scan.ignoreItem, onPin: requestPin, onSkip: scan.skipItem,
                onInspect: { scan.inspectedKey = $0.key }
            )
            caskTransparencyNote(casks: groups.apps.filter { $0.kind == .cask })
        }
        if !groups.cli.isEmpty {
            UpdateSection(
                title: tr("Narzędzia CLI"), tint: .wegaInfo, ordinal: groups.ordinal(of: .cli),
                items: groups.cli,
                showsSource: true,
                selected: $scan.selected, inspectedKey: scan.inspectedKey,
                onIgnore: scan.ignoreItem, onPin: requestPin, onSkip: scan.skipItem,
                onInspect: { scan.inspectedKey = $0.key }
            )
        }
        queuedCaskSection(replacements)
        if !groups.needsYou.isEmpty {
            ManualUpdateSection(
                items: groups.needsYou, busyToken: scan.manualBusy,
                onInstall: { token in Task { await scan.installManual(token: token) } },
                title: tr("Wymaga Twojego działania"),
                tint: .wegaToffee, ordinal: groups.ordinal(of: .needsYou),
                caption: tr("Te aktualizacje kończy producent albo Ty. Przy każdej Wega podpowiada, jak."),
                inspectedKey: scan.inspectedKey, onIgnore: scan.ignoreManual,
                onPin: requestPinManual, onSkip: scan.skipManual,
                onInspect: { scan.inspectedKey = "m:" + $0.path.path }
            )
        }
        if updateFilter == .all || updateFilter == .apps {
            ForEach(scan.unresolvedDockerItems) { item in
                UnresolvedDockerUpdateRow(item: item) { scan.inspectedKey = item.key }
            }
            ForEach(scan.unresolvedServiceItems) { item in
                UnresolvedServiceUpdateRow(item: item) { scan.inspectedKey = item.key }
            }
        }
    }
}

extension UpdateView {
    /// LT-01 — a source Wega cannot roll back says so: under its header when the list is
    /// grouped by source, on each of its rows when grouped by urgency (UX-18), instead of
    /// letting the cask shield imply a net it does not have. Casks carry their own verdict.
    static func rollbackCaption(for kind: OutdatedItem.Kind) -> String? {
        switch kind {
        case .formula:  return tr("Bez automatycznego cofnięcia — Homebrew nie zachowuje poprzednich wersji formuł.")
        case .appStore: return tr("Bez automatycznego cofnięcia — App Store nie pozwala wrócić do poprzedniej wersji.")
        case .npm:      return tr("Bez automatycznego cofnięcia — npm nie zachowuje poprzednich wersji pakietów.")
        case .cask:     return nil
        }
    }
}
