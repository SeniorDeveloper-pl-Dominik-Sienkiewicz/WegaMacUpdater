import SwiftUI
import MacUpdaterCore

@MainActor @Observable
final class InventorySession {
    var search = ""
    var anchor: String?
    var filter = InventorySourceFilter.all
    private let defaults: UserDefaults
    var layout: InventoryLayout {
        didSet {
            if oldValue != layout { defaults.set(layout.saved, forKey: InventoryLayout.storageKey) }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        layout = InventoryLayout(saved: defaults.string(forKey: InventoryLayout.storageKey) ?? "")
    }

    var order: InventoryView.Order {
        get { layout.order }
        set { layout.order = newValue }
    }
    var sortAsc: Bool {
        get { layout.ascending }
        set { layout.ascending = newValue }
    }
    var needsCheckingOnly = false
    var largeUnusedOnly = false
    private var selected: ApplicationInfo?

    func prepare(search query: String?) {
        guard let query else { return }
        search = query
        anchor = nil
        selected = nil
        filter = .all
        needsCheckingOnly = false
        largeUnusedOnly = false
    }

    func inspect(_ app: ApplicationInfo) { selected = app }

    func resolve(in apps: [ApplicationInfo]) -> ApplicationInfo? {
        guard let selected else { return nil }
        return apps.first { $0.installation == selected.installation && $0.bundleIdentifier == selected.bundleIdentifier }
    }
}

@MainActor
enum InventoryDestination {
    static func rule(for app: ApplicationInfo, scan: ScanStore) -> RuleSubject? {
        target(app, scan: scan, manual: scan.manualCandidates, packages: scan.itemCandidates).map(RuleSubject.init)
    }

    static func key(for app: ApplicationInfo, scan: ScanStore) -> String? {
        switch target(app, scan: scan, manual: scan.visibleManual, packages: scan.allItems) {
        case .manual(let match): "m:" + match.path.path
        case .outdated(let item, _): item.key
        case nil: nil
        }
    }

    private static func target(_ app: ApplicationInfo, scan: ScanStore, manual: [ManualOutdatedApp],
                               packages: [OutdatedItem]) -> InspectedUpdate? {
        if let match = manual.first(where: {
            InstallationIdentity(path: $0.path) == app.installation &&
            ($0.bundleIdentifier == nil || $0.bundleIdentifier == app.bundleIdentifier) && $0.installedVersion == app.version
        }) { return .manual(match) }
        guard let check = scan.installationChecks.first(where: {
            InstallationIdentity(path: $0.path) == app.installation && $0.bundleIdentifier == app.bundleIdentifier
        }), check.status(for: app) == .updateAvailable else { return nil }
        let keys = Set(check.sources.filter { $0.outcome == .outdated }.compactMap(\.policyKey))
        return packages.first { item in
            if item.kind == .cask {
                guard item.name == check.caskToken else { return false }
                guard let path = scan.caskIconPaths[item.name] else { return true }
                return InstallationIdentity(path: path) == app.installation
            }
            return item.kind == .appStore && keys.contains(item.policyKey)
        }.map { .outdated($0, iconPath: app.path) }
    }
}

struct HistoryDiagnostics {
    let operationID: UUID?
    let token: String
    func matching(_ entries: [LogEntry]) -> [LogEntry]? {
        guard let operationID else { return nil }
        let matches = entries.filter { entry in
            entry.level == .error && entry.operationID == operationID && entry.operationToken == token
        }
        return matches.isEmpty ? nil : matches
    }
}
