import MacUpdaterCore

/// What the page of editor extensions says. No file states a newer version, so nothing here suggests
/// an update. A profile's own name is never used: profiles are numbered in the editor's order, which
/// a new profile joins at the end.
enum AIToolsEditorText {
    static func page(_ reports: [EditorExtensionReport]) -> AIToolsSourcePage {
        var notes: [String] = []
        var groups: [AIToolsSourceGroup] = []
        var readCount = 0
        for report in reports {
            let editor = name(report.editor)
            switch report.outcome {
            case .read(let list):
                readCount += 1
                notes += Self.notes(list, editor: editor)
                if let group = group(list, of: report.editor) { groups.append(group) }
            case .notFound:
                notes.append(trf("%@: nie znalazłam jego rozszerzeń na tym Macu.", editor))
            case .failed(.noPermission):
                notes.append(trf("%@: macOS nie pozwala mi czytać jego plików.", editor))
            case .failed(.damagedData):
                notes.append(trf("%@: nie umiem odczytać listy rozszerzeń.", editor))
            }
        }
        if reports.allSatisfy({ $0.outcome == .notFound }) {
            return AIToolsSourcePage(summary: tr("Nie znalazłam VS Code ani Cursora"), groups: [])
        }
        let summary = readCount == 0
            ? tr("Nie umiem odczytać rozszerzeń")
            : trp("%@ rozszerzeń", groups.reduce(0) { $0 + $1.entries.count })
        return AIToolsSourcePage(summary: summary, notes: notes, groups: groups)
    }

    static func name(_ editor: AIToolsAgent) -> String {
        editor == .cursor ? "Cursor" : "VS Code"
    }

    static func missing(_ editor: AIToolsAgent) -> String {
        trf("Nie znalazłam %@ na tym Macu, więc nie mam gdzie tego otworzyć.", name(editor))
    }

    static func notOpened(_ editor: AIToolsAgent) -> String {
        trf("Nie udało mi się otworzyć %@.", name(editor))
    }

    /// What there is to know before opening an extension's page, or why there is no button for it.
    private static func opening(_ found: EditorExtension, hasAddress: Bool) -> String? {
        guard found.editor == .vsCode else {
            return trf("Nie znam pewnego adresu, który otwiera rozszerzenie w %@, więc nie ma tu przycisku.",
                       name(found.editor))
        }
        guard hasAddress else {
            return tr("Nazwa tego rozszerzenia ma nietypowy zapis, więc nie otworzę jego strony.")
        }
        guard found.profile != nil else { return nil }
        return trf("%@ otworzy się w swoim bieżącym profilu, a nie w tym z tej pozycji.", name(found.editor))
    }

    private static func profileLabel(_ id: String?, in list: EditorExtensionList) -> String {
        guard let id, let index = list.profiles.firstIndex(where: { $0.id == id }) else {
            return tr("profil domyślny")
        }
        return trf("profil %@", "\(index + 1)")
    }

    private static func notes(_ list: EditorExtensionList, editor: String) -> [String] {
        var notes: [String] = []
        if list.extensions.contains(where: { $0.changeBlock == .productUnconfirmed }) {
            notes.append(trf("%@: nie potwierdziłam, który program odpowiada za te pliki, więc tylko je czytam.", editor))
        }
        let isComplete = list.areProfilesReadable && list.unreadableEntryCount == 0
            && list.profiles.allSatisfy { $0.list == .own || $0.list == .sharesDefault }
        if list.extensions.isEmpty, isComplete {
            notes.append(trf("%@: w jego liście nie ma rozszerzeń.", editor))
        }
        if !list.areProfilesReadable {
            notes.append(trf("%@: nie umiem odczytać listy profili, więc pokazuję tylko profil domyślny.", editor))
        }
        for profile in list.profiles {
            let label = profileLabel(profile.id, in: list)
            switch profile.list {
            case .own: break
            case .sharesDefault: notes.append(trf("%@, %@: używa rozszerzeń profilu domyślnego.", editor, label))
            case .unreadable: notes.append(trf("%@, %@: nie umiem odczytać listy rozszerzeń tego profilu.", editor, label))
            }
        }
        if list.unreadableEntryCount > 0 {
            let count = trp("%@ pozycji", list.unreadableEntryCount)
            notes.append(trf("%@: nie umiem odczytać części wpisów: %@.", editor, count))
        }
        if list.hasRemoteWindows {
            notes.append(trf("%@: rozszerzeń z okien zdalnych tu nie ma, bo są po drugiej stronie.", editor))
        }
        return notes
    }

    /// The default profile first, then the others by their number, each by identifier.
    private static func group(_ list: EditorExtensionList, of editor: AIToolsAgent) -> AIToolsSourceGroup? {
        guard !list.extensions.isEmpty else { return nil }
        let order: [String?] = [nil] + list.profiles.map(\.id)
        let entries = order.flatMap { profile in
            list.extensions
                .filter { $0.profile == profile }
                .sorted { $0.id.lowercased() < $1.id.lowercased() }
                .map { entry($0, profile: profileLabel(profile, in: list)) }
        }
        let unconfirmed = list.extensions.contains { $0.changeBlock == .productUnconfirmed }
        return AIToolsSourceGroup(
            id: editor.rawValue,
            title: unconfirmed ? trf("%@ (produkt niepotwierdzony)", name(editor)) : name(editor),
            entries: entries
        )
    }

    private static func entry(_ found: EditorExtension, profile: String) -> AIToolsSourceEntry {
        let block: String? = switch found.changeBlock {
        case .productUnconfirmed: tr("Nie potwierdziłam, że to ten produkt, więc niczego w nim nie zmienię.")
        case .noSelectableProfile: tr("Tego profilu nie umiem wskazać edytorowi, więc niczego w nim nie zmienię.")
        case nil: nil
        }
        let hasAddress = AIToolsEditorOpener.address(found.editor, extensionID: found.id) != nil
        let explanation = [
            tr("Rozszerzenia aktualizuje sam edytor. Pliki na tym Macu nie mówią, czy jest nowsza wersja, więc tego nie oceniam."),
            block,
            opening(found, hasAddress: hasAddress),
        ]
        return AIToolsSourceEntry(
            id: found.item.key,
            name: found.name,
            detail: "\(found.publisher) · \(profile)",
            version: found.version,
            explanation: explanation.compactMap { $0 }.joined(separator: " "),
            rows: [
                AIToolsDetailsRow(label: tr("Wydawca"), value: found.publisher),
                AIToolsDetailsRow(label: tr("Wersja"), value: found.version),
                AIToolsDetailsRow(label: tr("Profil"), value: profile),
            ],
            action: hasAddress ? .openInEditor(found.editor, extensionID: found.id) : nil,
            item: found.item
        )
    }
}
