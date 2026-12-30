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
    static func plugins(
        _ plugins: [AIToolsPlugin], in filter: AIToolsFilter, rules: [String: UpdatePolicyEntry] = [:]
    ) -> [AIToolsPlugin] {
        func rank(_ plugin: AIToolsPlugin) -> Int {
            plugin.isNewer(after: rules) ? 0 : plugin.needsAttention ? 1 : 2
        }
        return plugins
            .filter { plugin in
                switch filter {
                case .available: plugin.isNewer(after: rules)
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
    static func detail(of plugin: AIToolsPlugin, rules: [String: UpdatePolicyEntry] = [:]) -> String {
        detailParts(of: plugin, rules: rules).joined(separator: " · ")
    }

    /// `nil` when the entries differ in version: the chip already says it is not determined.
    static func version(of plugin: AIToolsPlugin) -> AIToolsRowVersion? {
        if plugin.comparison == .noData(.entriesDifferInVersion) { return nil }
        let installed = plugin.installedVersion ?? plugin.installedRevision.map(AIToolsDetailsText.short) ?? tr("bez wersji")
        guard plugin.isNewer, let offered = plugin.evidence.offered else {
            return AIToolsRowVersion(installed: installed, newer: nil)
        }
        switch offered {
        case .version(let text):  return AIToolsRowVersion(installed: installed, newer: text)
        case .revision(let text): return AIToolsRowVersion(installed: installed, newer: AIToolsDetailsText.short(text))
        }
    }

    /// What VoiceOver reads for a row: a newer version in words, not as an arrow.
    static func spoken(_ plugin: AIToolsPlugin, rules: [String: UpdatePolicyEntry] = [:]) -> String {
        var parts = [plugin.displayName] + detailParts(of: plugin, rules: rules) + [AIToolsChip(plugin.comparison).text]
        if let version = version(of: plugin) {
            parts.append(version.newer.map { trf("masz %@, w katalogu %@", version.installed, $0) } ?? version.installed)
        }
        return parts.joined(separator: ", ")
    }

    /// `nil` for „Wszystkie”: a list without plugins is a screen of its own.
    static func emptyText(_ filter: AIToolsFilter) -> String? {
        switch filter {
        case .available: return tr("Żaden plugin nie ma nowszej wersji w katalogu.")
        case .attention: return tr("Żaden plugin nie wymaga uwagi.")
        case .all:       return nil
        }
    }

    /// How many installs of other scopes are left out, or `nil` when there are none. The screen
    /// without plugins (`withoutList`) words it its own way.
    static func otherScopes(_ result: AIToolsCheckResult, withoutList: Bool) -> String? {
        let count = result.otherScopeCount
        guard count > 0 else { return nil }
        switch (result.otherScopesAreProjectsOnly, withoutList) {
        case (true, false):  return trp("%@ innych należy do projektów, więc ich tu nie ma.", count)
        case (false, false): return trp("%@ innych ma inny zakres, więc ich tu nie ma.", count)
        case (true, true):   return trp("%@ innych należy do projektów, więc ich tu nie pokazuję.", count)
        case (false, true):  return trp("%@ innych ma inny zakres, więc ich tu nie pokazuję.", count)
        }
    }

    /// The sentence below the list.
    static func scopeSentence(_ result: AIToolsCheckResult) -> String {
        [tr("Pokazuję pluginy zainstalowane dla Ciebie."), otherScopes(result, withoutList: false)]
            .compactMap { $0 }
            .joined(separator: " ")
    }

    static func checkedLine(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        trf("Sprawdzono %@ · z plików Claude Code na tym Macu, bez połączenia z siecią",
            AIToolsDates.moment(date, now: now, calendar: calendar))
    }

    private static func detailParts(of plugin: AIToolsPlugin, rules: [String: UpdatePolicyEntry]) -> [String] {
        [
            plugin.catalogName,
            plugin.isEnabled == false ? tr("wyłączony") : nil,
            plugin.isUpdateHidden(by: rules) ? tr("reguła ukrywa aktualizację") : nil,
        ].compactMap { $0 }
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
