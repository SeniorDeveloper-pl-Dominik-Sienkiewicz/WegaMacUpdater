import SwiftUI
import MacUpdaterCore

/// Presentation for `SidebarSelection`. Lives in the app target because `tr()` and `SidebarTab`
/// do; only `filter` could be computed in Core.
extension SidebarSelection {
    /// The legacy tab this selection belongs to. `WegaState.forTab(_:)` still keys off it, and
    /// `UpdateView.onNavigate` still speaks it.
    var tab: SidebarTab {
        switch self {
        case .updates:   return .update
        case .migration: return .migration
        case .inventory: return .inventory
        case .aiTools:   return .aiTools
        case .history:   return .history
        case .rollback:  return .rollback
        case .uninstall: return .uninstall
        case .cleanup:   return .cleanup
        case .rules:     return .rules
        case .schedule:  return .schedule
        case .sources:   return .sources
        case .logs:      return .logs
        }
    }

    var label: String {
        switch self {
        // UX-16 — one destination: the category is the scope bar's, not the title's.
        case .updates:            return tr("Aktualizacje")
        case .migration:          return tr("Do Homebrew")
        case .inventory:          return tr("Spis aplikacji")
        case .aiTools:            return tr("Narzędzia AI")
        case .history:            return tr("Historia")
        case .rollback:           return tr("Cofnij aktualizacje")
        case .uninstall:          return tr("Odinstaluj aplikacje")
        case .cleanup:            return tr("Porządki")
        case .rules:              return tr("Reguły aktualizacji")
        case .schedule:           return tr("Harmonogram")
        case .sources:            return tr("Stan źródeł")
        case .logs:               return tr("Logi")
        }
    }

    /// Shown as `.navigationSubtitle`, where the deleted 44 pt strip showed `SidebarTab.hint`.
    var hint: String { tab.hint }

    var systemImage: String {
        switch self {
        case .updates(.all):      return "arrow.triangle.2.circlepath"
        case .updates(.apps):     return "square.grid.2x2"
        case .updates(.cli):      return "terminal"
        case .updates(.security): return "shield.lefthalf.filled"
        case .updates(.attention): return "exclamationmark.triangle"
        case .migration:          return "arrow.right.doc.on.clipboard"
        case .inventory:          return "tablecells"
        case .aiTools:            return "puzzlepiece.extension"
        case .history:            return "clock.arrow.circlepath"
        case .rollback:           return "arrow.uturn.backward.circle"
        case .uninstall:          return "trash"
        case .cleanup:            return "sparkles"
        case .rules:              return "slider.horizontal.3"
        case .schedule:           return "calendar.badge.clock"
        case .sources:            return "antenna.radiowaves.left.and.right"
        case .logs:               return "doc.text.magnifyingglass"
        }
    }

    /// Widens `UpdateView.onNavigate`'s `SidebarTab` back into a selection.
    static func forTab(_ tab: SidebarTab) -> SidebarSelection {
        switch tab {
        case .update:    return .updates(.all)
        case .history:   return .history
        case .rollback:  return .rollback
        case .uninstall: return .uninstall
        case .cleanup:   return .cleanup
        case .migration: return .migration
        case .inventory: return .inventory
        case .aiTools:   return .aiTools
        case .rules:     return .rules
        case .schedule:  return .schedule
        case .sources:   return .sources
        case .logs:      return .logs
        }
    }
}

/// UX-16 — the sidebar shows one Updates row; the category filter lives in the scope bar
/// above the list but still travels in the selection, so it is persisted and restored.
extension SidebarSelection {
    /// The sidebar row this selection highlights: every filtered Updates list is the one row.
    var sidebarRow: SidebarSelection {
        if case .updates = self { return .updates(.all) }
        return self
    }

    /// The selection after the user picks `pick` in the sidebar. Picking the Updates row while
    /// already on Updates keeps the chosen scope; arriving from elsewhere starts unfiltered.
    func applyingSidebarPick(_ pick: SidebarSelection) -> SidebarSelection {
        if case .updates = pick, case .updates = self { return self }
        return pick
    }
}

/// „Narzędzia AI” is the one destination that can be hidden, and the one whose side panel depends on
/// what the screen shows. Both come in as values, because a destination knows no store.
extension SidebarSelection {
    /// Where the window goes with this selection: a hidden section gives way to the first screen.
    func reachable(aiToolsVisible: Bool) -> SidebarSelection {
        self == .aiTools && !aiToolsVisible ? .initial : self
    }

    /// Whether the side panel can be opened here.
    func offersInspector(aiToolsHasList: Bool) -> Bool {
        tab.supportsInspector && (self != .aiTools || aiToolsHasList)
    }
}
