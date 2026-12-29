import Foundation
import MacUpdaterCore

/// The filters above the plugin list, in the order they are shown.
enum AIToolsFilter: CaseIterable { case available, attention, all }

/// The rules of the plugin list, as data and sentences; `AIToolsPluginListView` only draws them.
enum AIToolsPluginListText {
    static func label(_ filter: AIToolsFilter) -> String {
        switch filter {
        case .available: return tr("Dostępne")
        case .attention: return tr("Wymaga uwagi")
        case .all:       return tr("Wszystkie")
        }
    }

    /// The plugins of a filter: newer first, then those needing attention, then the rest, each by
    /// name and then by catalog.
    static func plugins(_ plugins: [AIToolsPlugin], in filter: AIToolsFilter) -> [AIToolsPlugin] {
        func rank(_ plugin: AIToolsPlugin) -> Int {
            plugin.isNewer ? 0 : plugin.needsAttention ? 1 : 2
        }
        return plugins
            .filter { plugin in
                switch filter {
                case .available: plugin.isNewer
                case .attention: plugin.needsAttention
                case .all:       true
                }
            }
            .sorted { first, second in
                if rank(first) != rank(second) { return rank(first) < rank(second) }
                let byName = first.displayName.localizedCaseInsensitiveCompare(second.displayName)
                if byName != .orderedSame { return byName == .orderedAscending }
                return (first.catalogName ?? "").localizedCaseInsensitiveCompare(second.catalogName ?? "") == .orderedAscending
            }
    }
}

extension AIToolsChip {
    init(_ comparison: AIToolsComparison) {
        switch comparison {
        case .newer:                  self = .newer
        case .notComparable:          self = .cannotTell
        case .noData(.catalogDamaged): self = .damagedCatalog
        case .noData:                 self = .notDetermined
        case .equal:                  self = .matches
        case .older:                  self = .older
        }
    }
}
