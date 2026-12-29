import MacUpdaterCore

/// The refresh of one catalog, the only thing here that runs a command. It starts on a confirmed
/// click and never by itself.
///
/// Stopping cancels the task and frees the row at once, while the command may still be ending. A
/// cancelled refresh therefore no longer owns a row: its end only has the files read again.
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
        let earlier = refreshTask
        let run = newestRun
        refreshTask = Task { [weak self, refresher] in
            // Every refresh rewrites the same list of catalogs, so a stopped command ends first.
            await earlier?.value
            let end: AIToolsRefreshEnd
            if !Task.isCancelled, self?.isResultCurrent == true {
                end = await refresher.refresh(catalog: name)
            } else {
                end = .notStarted
            }
            self?.finishRefresh(confirmedAfter: run, with: Task.isCancelled ? nil : end)
        }
    }

    /// „Zatrzymaj”: frees the row at once and leaves no text.
    func stopRefresh() {
        guard let catalog = refreshingCatalog else { return }
        refreshes[catalog] = nil
        endedRefresh = nil
        refreshTask?.cancel()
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

    /// `end` is `nil` for a stopped refresh. `run` was the newest run number at the confirmation.
    private func finishRefresh(confirmedAfter run: Int, with end: AIToolsRefreshEnd?) {
        guard switchedOffRun <= run else { return }
        endedRefresh = end
        startCheck()
    }
}
