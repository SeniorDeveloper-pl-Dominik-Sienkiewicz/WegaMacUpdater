import MacUpdaterCore

/// What the page of Gemini CLI extensions says. No file states a newer version, so nothing here
/// claims one, and no word says that Gemini CLI itself is installed.
enum AIToolsGeminiText {
    static func page(_ outcome: GeminiExtensionOutcome) -> AIToolsSourcePage {
        switch outcome {
        case .read(let list):
            return page(list)
        case .notFound:
            return AIToolsSourcePage(summary: tr("Nie znalazłam rozszerzeń Gemini CLI"), groups: [])
        case .failed(.noPermission):
            return AIToolsSourcePage(
                summary: tr("Nie mam dostępu do rozszerzeń Gemini CLI"),
                notes: [tr("macOS nie pozwala mi czytać folderu rozszerzeń Gemini CLI. Sprawdź uprawnienia tego folderu.")],
                groups: []
            )
        case .failed(.damagedData):
            return AIToolsSourcePage(
                summary: tr("Nie umiem odczytać rozszerzeń"),
                notes: [tr("Folder rozszerzeń Gemini CLI jest uszkodzony albo wygląda inaczej, niż znam.")],
                groups: []
            )
        }
    }

    private static func page(_ list: GeminiExtensionList) -> AIToolsSourcePage {
        let entries = list.extensions
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
            .map(entry)
        let notes = [
            tr("Czytam tylko pliki rozszerzeń i nie uruchamiam Gemini CLI, więc nie wiem, czy sam program jest na tym Macu."),
            list.unreadableCount > 0
                ? trf("Nie umiem odczytać części rozszerzeń: %@.", trp("%@ pozycji", list.unreadableCount))
                : nil,
        ]
        return AIToolsSourcePage(
            summary: trp("%@ rozszerzeń", entries.count),
            notes: notes.compactMap { $0 },
            groups: entries.isEmpty ? [] : [AIToolsSourceGroup(id: "extensions", entries: entries)]
        )
    }

    private static func entry(_ found: GeminiExtension) -> AIToolsSourceEntry {
        // A name that begins with a hyphen would be read by a command as an option.
        let item: AIToolsItem? = found.install.isRemote && AIToolsCatalogName.isAccepted(found.name)
            ? .geminiExtension(name: found.name)
            : nil
        let detail = [installName(found.install), found.isEnabled == false ? tr("wyłączone") : nil]
        return AIToolsSourceEntry(
            id: AIToolsItem.geminiExtension(name: found.name).key,
            name: found.name,
            detail: detail.compactMap { $0 }.joined(separator: " · "),
            version: found.version,
            explanation: explanation(found.install),
            rows: rows(found, item: item),
            item: item
        )
    }

    private static func installName(_ install: GeminiExtensionInstall) -> String {
        switch install {
        case .git: tr("Repozytorium Git")
        case .release: tr("Wydanie z GitHuba")
        case .localCopy: tr("Kopia folderu z tego Maca")
        case .link: tr("Dowiązanie do folderu na tym Macu")
        case .unknown: tr("Pochodzenie nieustalone")
        }
    }

    private static func explanation(_ install: GeminiExtensionInstall) -> String {
        switch install {
        case .git, .release:
            tr("Gemini CLI pyta przy aktualizacji o zgodę, a ja nie odpowiadam za Ciebie. Zaktualizuj to rozszerzenie w Gemini CLI.")
        case .localCopy:
            tr("To kopia folderu z tego Maca. Nie wiem, czy ten folder się od tego czasu zmienił.")
        case .link:
            tr("To dowiązanie: rozszerzenie zmienia się razem ze swoim folderem, więc nie ma czego aktualizować.")
        case .unknown:
            tr("Nie umiem ustalić, skąd pochodzi, więc niczego w nim nie zmienię.")
        }
    }

    private static func rows(_ found: GeminiExtension, item: AIToolsItem?) -> [AIToolsDetailsRow] {
        let unknown = tr("Nie ustalono")
        func count(_ value: Int?) -> String { value.map { "\($0)" } ?? unknown }
        // The reader lists only names of letters, digits and hyphens; `item` has ruled out a leading hyphen.
        let command = item.map { _ in
            AIToolsDetailsRow(label: tr("Polecenie aktualizacji"), value: "gemini extensions update \(found.name)")
        }
        return [
            AIToolsDetailsRow(label: tr("Wersja"), value: found.version),
            AIToolsDetailsRow(label: tr("Źródło"),
                              value: found.install == .unknown ? unknown : installName(found.install)),
            AIToolsDetailsRow(label: tr("Stan"),
                              value: found.isEnabled.map { $0 ? tr("Włączone") : tr("Wyłączone") } ?? unknown),
            AIToolsDetailsRow(label: tr("Serwery MCP"), value: count(found.contents.mcpServers)),
            AIToolsDetailsRow(label: tr("Polecenia"), value: count(found.contents.commands)),
            AIToolsDetailsRow(label: tr("Pliki z kontekstem"), value: count(found.contents.contextFiles)),
            AIToolsDetailsRow(label: tr("Hooki"), value: count(found.contents.hooks)),
            AIToolsDetailsRow(label: tr("Skille"), value: count(found.contents.skills)),
        ] + [command].compactMap { $0 }
    }
}
