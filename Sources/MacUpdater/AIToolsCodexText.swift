import MacUpdaterCore

/// What the page of Codex plugins says. Wega has no action for any of them, whatever the version of
/// Codex, and no count of updates comes from here.
enum AIToolsCodexText {
    /// `nil` stands for a read that was cancelled.
    static func page(_ outcome: AIToolsCodexPluginOutcome?) -> AIToolsSourcePage {
        switch outcome {
        case .result(let plugins):
            return page(plugins)
        case .notFound:
            return empty(tr("Nie znalazłam Codexa"))
        case .failed(.noPermission):
            return empty(tr("Nie mam dostępu do danych Codexa"),
                         note: tr("macOS nie pozwala mi czytać folderu Codexa. Sprawdź uprawnienia tego folderu."))
        case .failed(.damagedData):
            return empty(tr("Nie umiem odczytać danych Codexa"),
                         note: tr("Konfiguracja albo pliki Codexa są uszkodzone lub zapisane w formacie, którego nie znam."))
        case nil:
            return empty(tr("Nie dokończyłam odczytu."))
        }
    }

    private static func empty(_ summary: String, note: String? = nil) -> AIToolsSourcePage {
        AIToolsSourcePage(summary: summary, notes: [note].compactMap { $0 }, groups: [])
    }

    private static func page(_ result: AIToolsCodexPlugins) -> AIToolsSourcePage {
        func group(_ id: String, _ title: String, _ state: AIToolsCodexPluginState) -> AIToolsSourceGroup {
            AIToolsSourceGroup(id: id, title: title, entries: result.plugins.filter { $0.state == state }.map(entry))
        }
        let groups = [
            group("installed", tr("Zainstalowane"), .installed),
            group("remote", tr("Synchronizowane z konta"), .remote),
            group("missing", tr("W konfiguracji, bez plików"), .notDownloaded),
            AIToolsSourceGroup(id: "available", title: tr("Dostępne w katalogach, niezainstalowane"),
                               startsCollapsed: true, entries: result.available.map(availableEntry)),
        ]
        let notes = [
            tr("Pluginy aktualizuje sam Codex. Ja tylko czytam jego pliki i niczego w nim nie zmieniam."),
            result.plugins.contains { $0.state == .remote }
                ? tr("Wśród skilli nie ma tych z pluginów synchronizowanych z konta, bo z plików nie widać, czy są w użyciu.")
                : nil,
            result.unreadableKeyCount > 0
                ? trf("Nie umiem odczytać części konfiguracji Codexa: %@.", trp("%@ pozycji", result.unreadableKeyCount))
                : nil,
        ]
        return AIToolsSourcePage(
            summary: trp("%@ pluginów", result.plugins.count { $0.state == .installed }),
            notes: notes.compactMap { $0 },
            groups: groups.filter { !$0.entries.isEmpty }
        )
    }

    // MARK: - entries

    private static func entry(_ plugin: AIToolsCodexPlugin) -> AIToolsSourceEntry {
        let item = AIToolsItem.plugin(plugin.identity, of: .codex)
        let detail = [plugin.identity.catalog, plugin.isEnabled == false ? tr("wyłączony") : nil]
        return AIToolsSourceEntry(
            id: item.key,
            name: plugin.identity.name,
            detail: detail.compactMap { $0 }.joined(separator: " · "),
            badge: badge(plugin),
            version: plugin.installedVersion.map(shown),
            explanation: explanation(plugin),
            rows: rows(plugin),
            item: plugin.state == .notDownloaded ? nil : item
        )
    }

    private static func availableEntry(_ identity: AIToolsPluginIdentity) -> AIToolsSourceEntry {
        AIToolsSourceEntry(
            id: AIToolsItem.plugin(identity, of: .codex).key,
            name: identity.name,
            detail: identity.catalog,
            explanation: trf("Jest w kopii katalogu %@ na tym Macu, ale nie masz go zainstalowanego.", identity.catalog)
        )
    }

    private static func badge(_ plugin: AIToolsCodexPlugin) -> AIToolsSourceBadge? {
        if plugin.isClientManaged { return AIToolsSourceBadge(text: tr("Zarządza Codex"), variant: .neutral) }
        guard plugin.state == .installed, plugin.comparison == .newer else { return nil }
        let chip = AIToolsChip.newer
        return AIToolsSourceBadge(text: chip.text, variant: chip.variant)
    }

    private static func explanation(_ plugin: AIToolsCodexPlugin) -> String {
        let state: String? = switch plugin.state {
        case .installed: comparisonSentence(plugin)
        case .notDownloaded: tr("Codex ma go w konfiguracji, ale na tym Macu nie ma jego plików.")
        case .remote: tr("To kopia, którą Codex synchronizuje z Twojego konta. Z plików nie widać, czy jest w użyciu.")
        }
        let route: String? = switch plugin.updateRoute {
        case .managedByCodex: tr("Codex sam dba o aktualizacje tego pluginu, więc go nie ruszam.")
        case .redirect:
            tr("Aktualizacje tego pluginu należą do Codexa. Nie ma w nim aktualizacji jednego pluginu, więc sama go nie ruszam.")
        case nil: nil
        }
        return [state, route].compactMap { $0 }.joined(separator: " ")
    }

    private static func comparisonSentence(_ plugin: AIToolsCodexPlugin) -> String {
        let unknown = tr("Z plików na tym Macu nie wynika, czy jest nowsza wersja.")
        if case .noData(.catalogDamaged) = plugin.comparison {
            return trf("Nie umiem odczytać katalogu %@, więc nie mam z czym porównać.", plugin.identity.catalog)
        }
        guard let installed = plugin.installedVersion.map(shown) else { return unknown }
        let offered = offeredValue(plugin)
        switch plugin.comparison {
        case .equal:
            return trf("Masz %@, tyle samo co w katalogu.", installed)
        case .newer:
            return offered.map { trf("Masz %@, a w katalogu jest %@.", installed, $0) } ?? unknown
        case .older:
            return offered.map { trf("Masz %@, a w katalogu jest %@. Nie proponuję cofania wersji.", installed, $0) } ?? unknown
        case .notComparable, .noData:
            return unknown
        }
    }

    private static func offeredValue(_ plugin: AIToolsCodexPlugin) -> String? {
        switch plugin.evidence.offered {
        case .version(let version): version
        case .revision(let revision): AIToolsDetailsText.short(revision)
        case nil: nil
        }
    }

    private static func rows(_ plugin: AIToolsCodexPlugin) -> [AIToolsDetailsRow] {
        let unknown = tr("Nie ustalono")
        return [
            AIToolsDetailsRow(label: tr("Zainstalowana"), value: plugin.installedVersion.map(shown) ?? unknown),
            AIToolsDetailsRow(label: tr("W katalogu"), value: offeredValue(plugin) ?? unknown),
            AIToolsDetailsRow(label: tr("Katalog"), value: plugin.identity.catalog),
            AIToolsDetailsRow(label: tr("Stan"),
                              value: plugin.isEnabled.map { $0 ? tr("Włączony") : tr("Wyłączony") } ?? unknown),
        ]
    }

    private static func shown(_ version: String) -> String {
        AIToolsRevision.hasForm(version) ? AIToolsDetailsText.short(version) : version
    }
}
