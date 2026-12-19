import Foundation
import MacUpdaterCore

enum UpdateListGroup: String, Codable, Hashable {
    case apps, cli, security, needsYou
    case cask, formula, appStore, npm, docker, services, brewManual, otherManual, storeManual
    case replacements

    static func batch(_ kind: OutdatedItem.Kind, grouping: UpdateGrouping) -> Self {
        if grouping == .urgency { return kind.category == .apps ? .apps : .cli }
        switch kind {
        case .cask: return .cask
        case .formula: return .formula
        case .appStore: return .appStore
        case .npm: return .npm
        }
    }

    static func manual(_ app: ManualOutdatedApp, grouping: UpdateGrouping, security: Bool, replacement: Bool) -> Self {
        if grouping == .urgency && security { return .security }
        if replacement { return .replacements }
        if grouping == .urgency { return .needsYou }
        if DockerDesktopUpdatePolicy.isDocker(app) { return .docker }
        if ServiceVendorUpdatePolicy.profile(for: app) != nil { return .services }
        switch app.origin {
        case .brew: return .brewManual
        case .appStore: return .storeManual
        case .manual, .npm: return .otherManual
        }
    }
}

/// Presentation order never changes the planner's execution order or the identity of an installation.
struct UpdateTableState: Codable, Equatable {
    var layout = UpdateColumnLayout()
    static let storageKey = "wega.updates.layout.v1"
    var encoded: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    static func restore(_ data: Data) -> Self {
        guard data.count <= 8192, let value = try? JSONDecoder().decode(Self.self, from: data),
              value.layout.isValid else { return Self() }
        return value
    }

    private(set) var column: UpdateSortColumn?
    private(set) var ascending = true
    private(set) var collapsed: Set<UpdateListGroup> = []

    mutating func sort(by target: UpdateSortColumn) {
        ascending = column == target ? !ascending : true
        column = target
    }

    mutating func toggle(_ group: UpdateListGroup) {
        if !collapsed.insert(group).inserted { collapsed.remove(group) }
    }

    mutating func reveal(_ group: UpdateListGroup) {
        collapsed.remove(group)
    }

    func expandedItems(_ items: [OutdatedItem], grouping: UpdateGrouping) -> [OutdatedItem] {
        items.filter { !collapsed.contains(.batch($0.kind, grouping: grouping)) }
    }

    func ordered(
        _ items: [OutdatedItem], icons: [String: URL] = [:],
        protection: [String: RollbackProtection.Verdict] = [:]
    ) -> [OutdatedItem] {
        sorted(items) { item, field in
            switch field {
            case .name:
                return item.kind == .cask ? CaskDisplayName.name(token: item.name, appPath: icons[item.name]) : item.name
            case .installed: return item.from
            case .available: return item.to
            case .source: return item.kind == .cask ? "Homebrew" : item.kind.sourceLabel
            case .rollback:
                guard item.kind == .cask else { return "1" }
                guard let verdict = protection[item.name] else { return nil }
                return verdict == .protected ? "0" : "1"
            }
        }
    }

    func ordered(_ apps: [ManualOutdatedApp], replacementKeys: Set<String>) -> [ManualOutdatedApp] {
        sorted(apps) { app, field in
            switch field {
            case .name: return app.name
            case .installed: return app.installedVersion
            case .available: return app.availableVersion
            case .source: return app.source.badgeLabel
            case .rollback: return replacementKeys.contains(QueuedCaskReplacement.key(for: app)) ? "0" : "1"
            }
        }
    }

    private func sorted<Item>(_ items: [Item], by value: (Item, UpdateSortColumn) -> String?) -> [Item] {
        guard let column else { return items }
        // Swift's stable sort preserves scan order for equal values, including two missing versions.
        return items.map { ($0, value($0, column)) }.sorted { left, right in
            guard let lhs = left.1, !lhs.isEmpty else { return false }
            guard let rhs = right.1, !rhs.isEmpty else { return true }
            return lhs.localizedStandardCompare(rhs) == (ascending ? .orderedAscending : .orderedDescending)
        }.map(\.0)
    }
}

enum UpdateEmptyState {
    case current, hidden, incomplete

    static func resolve(complete: Bool, hidden: Int) -> Self {
        guard complete else { return .incomplete }
        return hidden > 0 ? .hidden : .current
    }
}
