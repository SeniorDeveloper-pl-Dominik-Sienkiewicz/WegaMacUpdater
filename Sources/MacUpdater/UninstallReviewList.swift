import Foundation
import MacUpdaterCore

/// The frozen state behind the Odinstaluj review sheet. It lists every selected app, hidden by search or
/// by the active pill or not, and lets one be removed again. Removing an app only drops what belongs to
/// it; the leftover plan is never recomputed.
struct UninstallReviewList {
    private(set) var targets: [ApplicationInfo]
    private(set) var routes: [String: UninstallRouteDecision]
    private(set) var runningStates: [String: RunningApplicationResolution]
    private(set) var copies: UninstallCopyPlan
    private(set) var leftoverGroups: [LeftoverGroup]
    private(set) var selectedLeftovers: Set<String>
    private var removed: [ApplicationInfo] = []

    /// `installed` is every app of the list, so the selected ones are found whatever the search or the pill
    /// hides; protected apps are never targets.
    init(
        installed: [ApplicationInfo], selected: Set<String>, protections: [String: UninstallProtection],
        routes: [String: UninstallRouteDecision], runningStates: [String: RunningApplicationResolution],
        copies: UninstallCopyPlan, leftoverGroups: [LeftoverGroup], selectedLeftovers: Set<String>
    ) {
        targets = UninstallSelection.targets(filtered: installed, selected: selected, protections: protections)
        self.routes = routes
        self.runningStates = runningStates
        self.copies = copies.selecting(targets)
        self.leftoverGroups = leftoverGroups
        self.selectedLeftovers = selectedLeftovers
    }

    var selected: Set<String> { Set(targets.map(\.id)) }

    var canConfirm: Bool { !targets.isEmpty }

    /// Takes one app out of the review. Its leftover group goes with it, and so do its ticked paths unless
    /// a remaining app's group lists the same path; that one keeps its tick and the uninstall's own guard
    /// (`UninstallFilePlan`) leaves it in place, because the removed app stays installed.
    mutating func remove(_ id: String) {
        guard let app = targets.first(where: { $0.id == id }) else { return }
        removed.append(app)
        targets.removeAll { $0.id == id }
        routes[id] = nil
        runningStates[id] = nil
        copies = copies.selecting(targets)
        leftoverGroups.removeAll { $0.id == id }
        let stillListed = Set(leftoverGroups.flatMap { $0.items.map(\.id) })
        selectedLeftovers.formIntersection(stillListed)
    }

    /// "zostaje — używa jej też X" for a leftover that an app taken out of the review also used, so the
    /// file stays; `nil` when no removed app is involved.
    func keptNote(for item: LeftoverItem) -> String? {
        let names = removed.filter { item.coTargets.contains($0.id) }.map(\.name)
        guard !names.isEmpty else { return nil }
        return trf("zostaje — używa jej też %@", names.joined(separator: ", "))
    }
}
