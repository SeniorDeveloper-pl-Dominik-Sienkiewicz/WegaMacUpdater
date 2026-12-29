import MacUpdaterCore

struct SidebarGroups {
    enum Group: Hashable, CaseIterable {
        case library, management, automation, diagnostics
    }

    private(set) var collapsed: Set<Group> = []

    mutating func reveal(_ selection: SidebarSelection) {
        collapsed.remove(selection.sidebarGroup)
    }

    subscript(expanded group: Group) -> Bool {
        get { !collapsed.contains(group) }
        set {
            if newValue { collapsed.remove(group) } else { collapsed.insert(group) }
        }
    }
}

extension SidebarSelection {
    var sidebarGroup: SidebarGroups.Group {
        switch self {
        case .updates, .inventory, .aiTools, .history: .library
        case .rollback, .migration, .uninstall, .cleanup: .management
        case .rules, .schedule: .automation
        case .logs, .sources: .diagnostics
        }
    }
}
