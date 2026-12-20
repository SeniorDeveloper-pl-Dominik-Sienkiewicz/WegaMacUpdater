import Foundation
import MacUpdaterCore

extension ScanStore {
    private var reconciledSourceUpdates: (items: [OutdatedItem], manual: [ManualOutdatedApp]) {
        let pendingPaths = Set(vendorHandoffs.map { InstallationIdentity(path: $0.path) })
        let pending = UpdatePlanner.attachingCaskPolicies(to: vendorHandoffs, installationChecks: installationChecks)
        let rows = manualOutdated.filter { !pendingPaths.contains(InstallationIdentity(path: $0.path)) } + pending
        return UpdatePlanner.reconciledUpdates(
            items: UpdatePlanner.outdatedItems(brew: brewOutdated, mas: masOutdated, npm: npmOutdated), manual: rows
        )
    }

    /// Every installable row the scan found, before the user's rules.
    var itemCandidates: [OutdatedItem] {
        UpdatePlanner.attachingReleaseNotes(
            to: reconciledSourceUpdates.items,
            manual: manualOutdated,
            caskAppPaths: caskIconPaths
        )
    }

    // Keys carry a source tag ("f:", "c:", "a:", "n:"); see UpdatePlanner.
    // Items the user has ignored or pinned below the available version are filtered out.
    var allItems: [OutdatedItem] {
        UpdatePlanner.applyPolicies(itemCandidates, policies: policyStore.policiesMap)
    }

    /// A row a rule hides leaves the queue with it, wherever the rule was written: a pin from
    /// the row's sheet or a rule from Settings, not only "Nie aktualizuj" and a skip. Only ever
    /// removes, so taking a rule back never puts the row into the queue. Fed every change of the
    /// policy store, before the store holds the new `entries`, so it reads them from here.
    func deselectRows(hiddenBy entries: [String: UpdatePolicyEntry]) {
        guard !selected.isEmpty, !entries.isEmpty else { return }
        let policies = entries.mapValues(\.policy)
        let hiddenPackages = itemCandidates
            .filter { UpdatePlanner.isSuppressed(key: $0.policyKey, availableVersion: $0.to, policies: policies) }
            .map(\.key)
        let manualVisibleKeys = Set(UpdatePlanner.applyPolicies(manualCandidates, policies: policies)
            .map(QueuedCaskReplacement.key(for:)))
        let hidden = hiddenPackages + selected.filter { $0.hasPrefix("m:") && !manualVisibleKeys.contains($0) }
        guard !selected.isDisjoint(with: hidden) else { return }
        selected.subtract(hidden)
    }

    /// The installable rows the active sidebar category actually renders.
    func visibleItems(for filter: UpdateFilter) -> [OutdatedItem] {
        UpdatePlanner.visibleItems(ServiceVendorUpdatePolicy.batchItems(DockerDesktopUpdatePolicy.batchItems(allItems)), filter: filter)
    }

    /// The exact visible rows the batch button, plan preview and confirmation describe.
    func updateTargets(for filter: UpdateFilter) -> [OutdatedItem] {
        visibleItems(for: filter).filter { selected.contains($0.key) }
            + queueableCaskReplacements(for: filter).filter { selected.contains($0.key) }.map(\.item)
    }

    var dockerManagedUpdates: [ManualOutdatedApp] {
        DockerDesktopUpdatePolicy.managedUpdates(items: allItems, appPaths: caskIconPaths, installationChecks: installationChecks)
    }

    var unresolvedDockerItems: [OutdatedItem] {
        let resolved = Set(dockerManagedUpdates.compactMap(\.caskPolicyToken))
        return allItems.filter { $0.kind == .cask && DockerDesktopUpdatePolicy.isDocker(token: $0.name) && !resolved.contains($0.name) }
    }

    var serviceManagedUpdates: [ManualOutdatedApp] {
        ServiceVendorUpdatePolicy.managedUpdates(items: allItems, appPaths: caskIconPaths, installationChecks: installationChecks)
    }

    /// A backstop for what the scan's own filter cannot reach (a restored snapshot): a vendor
    /// cask that a complete scan shows not installed or already current is no card.
    var unresolvedServiceItems: [OutdatedItem] {
        let covered = Set((serviceManagedUpdates + vendorHandoffs).compactMap(\.caskPolicyToken))
        let stale = ServiceVendorUpdatePolicy.staleVendorTokens(
            outdated: brewOutdated?.casks ?? [], installationChecks: installationChecks, scanComplete: lastScanComplete
        )
        return allItems.filter { item in
            item.kind == .cask && ServiceVendorUpdatePolicy.requiresVendor(token: item.name)
                && !covered.contains(item.name) && !stale.contains(item.name)
        }
    }

    /// Every manual update the scan found, before the user's rules.
    var manualCandidates: [ManualOutdatedApp] {
        let rows = reconciledSourceUpdates.manual
        let existingPaths = Set(rows.map { InstallationIdentity(path: $0.path) })
        let managed = (dockerManagedUpdates + serviceManagedUpdates).filter { !existingPaths.contains(InstallationIdentity(path: $0.path)) }
        return (rows + managed).map(DockerDesktopUpdatePolicy.vendorUpdate)
    }

    /// Manual updates with ignore/pin rules applied.
    var visibleManual: [ManualOutdatedApp] {
        UpdatePlanner.applyPolicies(manualCandidates, policies: policyStore.policiesMap)
    }

    /// UXP-11 — one entry per rule that hides something this scan found, in the order Settings
    /// lists them. A rule that hides nothing today (a pin the offer stays under) is not here.
    var rulesHidingResults: [UpdatePolicyEntry] {
        let policies = policyStore.policiesMap
        guard !policies.isEmpty else { return [] }
        let items = itemCandidates.map { (keys: [$0.policyKey], available: $0.to) }
        // The same two keys `UpdatePlanner.applyPolicies` reads for a manual app.
        let manual = manualCandidates.map { app in
            (keys: [app.policyKey] + (app.caskPolicyToken.map { [UpdatePlanner.key(name: $0, kind: .cask)] } ?? []),
             available: app.availableVersion)
        }
        let hiding = Set((items + manual).flatMap { candidate in
            candidate.keys.filter { UpdatePlanner.isSuppressed(key: $0, availableVersion: candidate.available, policies: policies) }
        })
        return policyStore.sortedEntries.filter { hiding.contains($0.key) }
    }

    /// The update currently shown in the inspector pane, resolved from `inspectedKey`
    /// against the same lists the list column renders — so the inspector always
    /// reflects live data (e.g. after a rescan) rather than a stale snapshot.
    var inspectedUpdate: InspectedUpdate? {
        guard let key = inspectedKey else { return nil }
        if let item = allItems.first(where: { $0.key == key }) {
            if item.kind == .cask, let managed = serviceManagedUpdates.first(where: { $0.caskPolicyToken == item.name }),
               let app = visibleManual.first(where: {
                   InstallationIdentity(path: $0.path) == InstallationIdentity(path: managed.path) && $0.bundleIdentifier == managed.bundleIdentifier
               }) {
                return .manual(app)
            }
            if item.kind == .cask, DockerDesktopUpdatePolicy.isDocker(token: item.name),
               let path = caskIconPaths[item.name],
               let app = visibleManual.first(where: { InstallationIdentity(path: $0.path) == InstallationIdentity(path: path) }) {
                return .manual(app)
            }
            return .outdated(item, iconPath: caskIconPaths[item.name])
        }
        if let app = visibleManual.first(where: { "m:" + $0.path.path == key }) {
            return .manual(app)
        }
        return nil
    }

    /// True when a manual app's release notes look like a security fix — used to
    /// narrow the manual sections when `updateFilter.isSecurityOnly`.
    func isSecurityApp(_ app: ManualOutdatedApp) -> Bool {
        app.releaseNotes.map { ReleaseNotesTriage.heuristic($0.plainText).isLikelySecurityFix } ?? false
    }

    /// A concrete reason to show this row: possible security fix, vendor/user action or explicit takeover.
    func requiresAttention(_ app: ManualOutdatedApp) -> Bool {
        manualUpdates(for: .attention).contains(app)
    }

    func manualUpdates(for filter: UpdateFilter) -> [ManualOutdatedApp] {
        switch filter {
        case .all, .apps: return visibleManual
        case .cli: return []
        case .security: return visibleManual.filter(isSecurityApp)
        case .attention:
            let automaticKeys = Set(queueableCaskReplacements(for: .all).filter(\.ownsInstallation).map(\.key))
            return visibleManual.filter { isSecurityApp($0) || !automaticKeys.contains(QueuedCaskReplacement.key(for: $0)) }
        }
    }

    /// Selections cannot survive invisibly across filters. Keeping this invariant in the
    /// store also protects a rebuilt SwiftUI tree whose first `onChange` never fires.
    func restrictSelection(to filter: UpdateFilter) {
        let currentKeys = visibleItems(for: filter).map(\.key) + queueableCaskReplacements(for: filter).map(\.key)
        selected.formIntersection(currentKeys)
    }

    /// Cask replacements are selected individually because the app may be taken over by Homebrew.
    func toggleAll(filter: UpdateFilter, expanded: Set<String>? = nil) {
        guard status == .results,
              ScanSelectionGate.allowsListSelection(isRefreshing: isRefreshing, isUpdating: updating) else { return }
        restrictSelection(to: filter)
        let keys = visibleItems(for: filter).map(\.key).filter { expanded?.contains($0) ?? true }
        selected = UpdatePlanner.toggledGroup(selected: selected, groupKeys: keys)
    }

    /// UXP-23 — ⇧⌘A: queues every batch row `filter` shows, never a manual app or a row a rule
    /// hides. Refused, like the select-all checkbox, while no result is on screen or while a
    /// refresh or update owns it.
    func selectAllVisible(filter: UpdateFilter, expanded: Set<String>? = nil) {
        guard status == .results,
              ScanSelectionGate.allowsListSelection(isRefreshing: isRefreshing, isUpdating: updating) else { return }
        restrictSelection(to: filter)
        selected.formUnion(visibleItems(for: filter).map(\.key).filter { expanded?.contains($0) ?? true })
    }

    /// Refused while an update runs: the rule would take a row the run may still be installing
    /// out of its queue. The list offers no menu then; this also covers every other caller.
    func ignoreItem(_ item: OutdatedItem) {
        guard !updating else { return }
        let previous = policyStore.entries[item.policyKey]
        policyStore.ignore(key: item.policyKey, name: item.name)
        selected.remove(item.key)
        noteRuleChange(key: item.policyKey, previous: previous, message: trf("Nie będę proponować aktualizacji %@.", item.name))
    }

    func ignoreManual(_ app: ManualOutdatedApp) {
        guard !updating else { return }
        let previous = policyStore.entries[app.policyKey]
        policyStore.ignore(key: app.policyKey, name: app.name)
        noteRuleChange(key: app.policyKey, previous: previous, message: trf("Nie będę proponować aktualizacji %@.", app.name))
    }

    /// UX-12 — skip just the version currently on offer; a later release surfaces again.
    /// No-op when the source can't name the available version (nothing concrete to skip), and
    /// refused while an update runs, like `ignoreItem`.
    func skipItem(_ item: OutdatedItem) {
        guard !updating, let version = item.to, !version.isEmpty else { return }
        let previous = policyStore.entries[item.policyKey]
        policyStore.skip(key: item.policyKey, name: item.name, version: version)
        selected.remove(item.key)
        noteRuleChange(key: item.policyKey, previous: previous,
                       message: trf("Pominęłam wersję %@ aplikacji %@. Następną pokażę.", version, item.name))
    }

    func skipManual(_ app: ManualOutdatedApp) {
        guard !updating, let version = app.availableVersion, !version.isEmpty else { return }
        let previous = policyStore.entries[app.policyKey]
        policyStore.skip(key: app.policyKey, name: app.name, version: version)
        noteRuleChange(key: app.policyKey, previous: previous,
                       message: trf("Pominęłam wersję %@ aplikacji %@. Następną pokażę.", version, app.name))
    }
}
