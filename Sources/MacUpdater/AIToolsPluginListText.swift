import Foundation
import MacUpdaterCore

/// The filters above the plugin list, in the order they are shown.
enum AIToolsFilter: CaseIterable { case available, attention, all }

/// What the version column of a row says: what is installed and, when newer, what the catalog has.
struct AIToolsRowVersion: Equatable {
    let installed: String
    let newer: String?
}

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

    /// The line under a plugin's name: its catalog and, for one certainly turned off, „wyłączony”.
    static func detail(of plugin: AIToolsPlugin) -> String {
        detailParts(of: plugin).joined(separator: " · ")
    }

    /// `nil` when the entries differ in version: the chip already says it is not determined.
    static func version(of plugin: AIToolsPlugin) -> AIToolsRowVersion? {
        if plugin.comparison == .noData(.entriesDifferInVersion) { return nil }
        let installed = plugin.installedVersion ?? plugin.installedRevision.map(short) ?? tr("bez wersji")
        guard plugin.isNewer, let offered = plugin.evidence.offered else {
            return AIToolsRowVersion(installed: installed, newer: nil)
        }
        switch offered {
        case .version(let text):  return AIToolsRowVersion(installed: installed, newer: text)
        case .revision(let text): return AIToolsRowVersion(installed: installed, newer: short(text))
        }
    }

    /// What VoiceOver reads for a row: a newer version in words, not as an arrow.
    static func spoken(_ plugin: AIToolsPlugin) -> String {
        var parts = [plugin.displayName] + detailParts(of: plugin) + [AIToolsChip(plugin.comparison).text]
        if let version = version(of: plugin) {
            parts.append(version.newer.map { trf("masz %@, w katalogu %@", version.installed, $0) } ?? version.installed)
        }
        return parts.joined(separator: ", ")
    }

    private static func detailParts(of plugin: AIToolsPlugin) -> [String] {
        [plugin.catalogName, plugin.isEnabled == false ? tr("wyłączony") : nil].compactMap { $0 }
    }

    private static func short(_ revision: String) -> String {
        String(revision.prefix(12))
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
