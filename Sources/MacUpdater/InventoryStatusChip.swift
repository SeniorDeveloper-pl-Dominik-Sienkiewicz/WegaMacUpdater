import MacUpdaterCore

/// The state chip one Spis aplikacji row draws, as data: a tone and a label, so the mapping is
/// checkable without rendering. Three statuses are drawn, four stay neutral with today's title,
/// and "w toku" shows only while this run is installing the app's own cask or App Store row.
struct InventoryStatusChip: Equatable {
    enum Tone: Equatable { case info, danger, success, neutral, inProgress }

    let tone: Tone
    let label: String

    init(presentation: InventoryCheckPresentation, board: UpdateRunBoard) {
        if Self.isInstalling(presentation.app, on: board) {
            tone = .inProgress
            label = tr("w toku")
        } else {
            tone = Self.tone(for: presentation.status)
            label = presentation.title
        }
    }

    /// The badge to draw, or `nil` for the neutral chip, which has no tint of its own.
    var badgeVariant: WegaBadgeVariant? {
        switch tone {
        case .info:       return .info
        case .danger:     return .danger
        case .success:    return .success
        case .inProgress: return .inProgress
        case .neutral:    return nil
        }
    }

    static func tone(for status: InstallationCheckStatus) -> Tone {
        switch status {
        case .updateAvailable: return .info
        case .failed:          return .danger
        case .current:         return .success
        case .stale, .notChecked, .noSource, .excluded: return .neutral
        }
    }

    private static func isInstalling(_ app: ApplicationInfo, on board: UpdateRunBoard) -> Bool {
        if let token = app.caskToken {
            return board.rows[UpdatePlanner.key(name: token, kind: .cask)] == .installing
        }
        guard let id = app.masAppID, !id.isEmpty else { return false }
        return board.lanes[.appStore] == .installing
            && board.planned.contains(UpdatePlanner.key(name: id, kind: .appStore))
    }
}
