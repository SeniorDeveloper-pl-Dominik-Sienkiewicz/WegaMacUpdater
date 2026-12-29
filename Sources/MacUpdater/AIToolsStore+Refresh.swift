import MacUpdaterCore

/// The refresh of one catalog, the only thing here that runs a command. It starts on a confirmed
/// click and never by itself.
///
/// Quitting Wega does nothing to a refresh. The user confirmed it, and Claude Code finishes it alone.
extension AIToolsStore {
    /// Refreshes the catalog `name` after the confirmation. What the command can see for itself,
    /// such as an unknown name, it checks right before it starts.
    func refreshCatalog(_ name: String) {
        guard isResultCurrent, setting != false, refreshingCatalog == nil else {
            // The check brings the reason to the buttons.
            startCheck()
            return
        }
        refreshes[name] = .running
        refreshTask = Task { [weak self, refresher] in
            let end = await refresher.refresh(catalog: name)
            self?.finishRefresh(with: end)
        }
    }

    /// Shows how the refresh ended. It is called when no check is left to wait for, so the text at
    /// the catalog never names the date from before the refresh.
    func showEndedRefresh() {
        guard let end = endedRefresh, let catalog = refreshingCatalog else { return }
        endedRefresh = nil
        refreshes[catalog] = switch end {
        case .notStarted, .ended(.stopped): nil
        case .ended(let outcome): .ended(outcome)
        }
    }

    // MARK: - Private

    private var isResultCurrent: Bool { result != nil && age == .current }

    /// The catalog whose row shows a running refresh.
    private var refreshingCatalog: String? { refreshes.first { $0.value == .running }?.key }

    private func finishRefresh(with end: AIToolsRefreshEnd) {
        endedRefresh = end
        startCheck()
    }
}
