import SwiftUI
import MacUpdaterCore

struct UpdateDisclosure: Sendable {
    let group: UpdateListGroup?
    let isCollapsed: Bool
    let toggle: (@MainActor @Sendable () -> Void)?
    static let fixed = UpdateDisclosure(group: nil, isCollapsed: false, toggle: nil)
}

extension EnvironmentValues {
    @Entry var updateDisclosure: UpdateDisclosure = .fixed
}

extension View {
    func updateDisclosure(_ disclosure: UpdateDisclosure) -> some View {
        environment(\.updateDisclosure, disclosure).id(disclosure.group)
    }
}

struct UpdateSearchJump: Equatable {
    let key: String
    let group: UpdateListGroup?
    let id = UUID()
}

extension UpdateView {
    func disclosure(_ group: UpdateListGroup) -> UpdateDisclosure {
        UpdateDisclosure(group: group, isCollapsed: table.collapsed.contains(group)) {
            table.toggle(group)
        }
    }

    var expandedBatch: [OutdatedItem] {
        table.expandedItems(visibleItems, grouping: grouping)
    }

    func revealMatch(_ key: String) {
        let group: UpdateListGroup?
        if let app = visibleManual.first(where: { QueuedCaskReplacement.key(for: $0) == key }) {
            let replacement = scan.queueableCaskReplacements(for: .all).contains { $0.key == key }
            group = .manual(app, grouping: grouping, security: scan.isSecurityApp(app), replacement: replacement)
        } else if let item = scan.allItems.first(where: { $0.key == key }) {
            group = .batch(item.kind, grouping: grouping)
        } else {
            group = nil
        }
        if let group { table.reveal(group) }
        searchJump = UpdateSearchJump(key: key, group: group)
    }
}
