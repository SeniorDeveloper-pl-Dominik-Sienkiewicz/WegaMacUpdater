import MacUpdaterCore

/// What the history says about one operation on an AI tool; `AIToolsHistoryCard` only draws it.
struct AIToolsHistoryText: Equatable {
    enum Tone { case good, uncertain, bad }

    let heading: String
    let name: String
    /// Where the item comes from and its versions.
    let detail: String
    let outcome: Outcome

    struct Outcome: Equatable {
        let status: String
        let tone: Tone
        let note: String?

        init(_ status: String, _ tone: Tone, _ note: String? = nil) {
            self.status = status
            self.tone = tone
            self.note = note
        }
    }

    init(_ entry: AIToolsOperationHistoryEntry) {
        let record = entry.record
        let isUndo = record.undoes != nil
        if let item = record.changedItem {
            heading = Self.heading(item, isUndo: isUndo)
            name = AIToolsChangeText.name(item)
            detail = [AIToolsRuleText.source(record.item), Self.versions(entry)].compactMap { $0 }.joined(separator: " · ")
            outcome = Self.outcome(of: entry, isUndo: isUndo)
        } else {
            heading = isUndo ? tr("Cofnięcie aktualizacji pluginu") : tr("Aktualizacja pluginu")
            name = record.plugin?.name ?? tr("Plugin, którego nazwy nie odczytałam")
            detail = ["Claude Code", record.plugin?.catalog, Self.versions(entry)].compactMap { $0 }.joined(separator: " · ")
            outcome = Self.pluginOutcome(of: entry.state)
        }
    }

    static var unreadable: String {
        tr("Nie umiem odczytać historii narzędzi AI. Zostawiam jej plik bez zmian. Dopóki go nie odczytam, niczego tu nie zaktualizuję.")
    }

    static func label(_ filter: AIToolsHistoryFilter) -> String {
        switch filter {
        case .all: tr("Wszystkie")
        case .aiTools: tr("Narzędzia AI")
        }
    }

    private static func heading(_ item: AIToolsItem, isUndo: Bool) -> String {
        switch item {
        case .skill: return isUndo ? tr("Cofnięcie aktualizacji skilla") : tr("Aktualizacja skilla")
        case .uvTool: return isUndo ? tr("Cofnięcie aktualizacji narzędzia") : tr("Aktualizacja narzędzia")
        case .model: return isUndo ? tr("Cofnięcie pobrania modelu") : tr("Ponowne pobranie modelu")
        case .plugin, .agentCLI, .mcpServer, .editorExtension, .geminiExtension: return isUndo ? tr("Cofnięcie zmiany") : tr("Zmiana")
        }
    }

    /// Of a skill, a uv tool or a model. Wega knows no more than the file: one that ended in an
    /// early phase was stopped before anything was replaced.
    private static func outcome(of entry: AIToolsOperationHistoryEntry, isUndo: Bool) -> Outcome {
        switch entry.state {
        case .running:
            .init(tr("Zmiana jeszcze trwa"), .uncertain)
        case .stoppedBeforeChange:
            .init(tr("Przerwano przed zmianą"), .uncertain, tr("Nic się nie zmieniło."))
        case .ended(.unchanged) where entry.record.phase == .planned || entry.record.phase == .copyMade:
            .init(tr("Przerwano przed zmianą"), .uncertain, tr("Nic się nie zmieniło."))
        case .unknown:
            .init(tr("Brak zapisanego wyniku"), .uncertain,
                  tr("Praca przerwała się w trakcie zmiany. Nie wiem, co po niej zostało."))
        case .undone:
            .init(tr("Cofnięto tę aktualizację"), .uncertain)
        case .ended(.updated):
            .init(isUndo ? tr("Przywrócono") : tr("Zaktualizowano"), .good)
        case .ended(.unchanged):
            .init(tr("Bez zmiany"), .uncertain, tr("Było potem to samo co przedtem."))
        case .ended(.otherTarget):
            .init(tr("Zainstalowało się co innego"), .uncertain, tr("Było potem co innego, niż pokazywał podgląd."))
        case .ended(.failed):
            .init(tr("Nie udało się"), .bad, tr("Nic się nie zmieniło."))
        case .ended(.unconfirmed):
            .init(tr("Nie potwierdzono"), .uncertain, tr("Nie udało mi się ustalić, co było potem zainstalowane."))
        }
    }

    private static func pluginOutcome(of state: AIToolsOperationState) -> Outcome {
        switch state {
        case .running:
            .init(tr("Aktualizacja jeszcze trwa"), .uncertain)
        case .stoppedBeforeChange:
            .init(tr("Przerwano przed zmianą"), .uncertain, tr("Nie zdążyłam niczego zmienić w tym pluginie."))
        case .unknown:
            .init(tr("Brak zapisanego wyniku"), .uncertain,
                  tr("Praca przerwała się w trakcie aktualizacji. Nie wiem, czy plugin się zmienił."))
        case .undone:
            .init(tr("Cofnięto tę aktualizację"), .uncertain)
        case .ended(.updated):
            .init(tr("Zaktualizowano"), .good,
                  tr("Żeby nowa wersja zadziałała, wczytaj ponownie pluginy w Claude Code albo zacznij nową sesję."))
        case .ended(.unchanged):
            .init(tr("Wersja się nie zmieniła"), .uncertain, tr("Nadal jest ta sama wersja co przed aktualizacją."))
        case .ended(.otherTarget):
            .init(tr("Zainstalowało się co innego"), .uncertain, tr("Po aktualizacji była inna wersja niż ta z planu."))
        case .ended(.failed):
            .init(tr("Aktualizacja się nie udała"), .bad, tr("Claude Code nie wykonał tej aktualizacji."))
        case .ended(.unconfirmed):
            .init(tr("Brak potwierdzenia"), .uncertain, tr("Nie udało mi się ustalić, która wersja jest zainstalowana."))
        }
    }

    /// Only a confirmed update shows the planned version as the installed one.
    private static func versions(_ entry: AIToolsOperationHistoryEntry) -> String? {
        let record = entry.record
        let candidate = record.candidateVersion ?? record.candidateRevision.map(AIToolsDetailsText.short)
        let version = record.previousVersion
        let revision = record.previousRevision.map(AIToolsDetailsText.short)
        // Both sides of an arrow are of one kind where that is known.
        let previous = record.candidateVersion == nil && record.candidateRevision != nil
            ? revision ?? version : version ?? revision
        if entry.state == .undone { return previous.map { trf("Przywrócona wersja: %@", $0) } }
        guard let candidate else { return previous.map { trf("Poprzednia wersja: %@", $0) } }
        let change = previous.map { "\($0) → \(candidate)" }
        if entry.state == .ended(.updated) { return change ?? trf("Zainstalowana wersja: %@", candidate) }
        return trf("Plan: %@", change ?? candidate)
    }
}
