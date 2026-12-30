import Foundation
import MacUpdaterCore

/// What the run and its result say. Only a fresh read that found the planned version counts as success.
enum AIToolsUpdateRunText {
    static func title(isStopping: Bool) -> String {
        isStopping ? tr("Zatrzymuję aktualizację pluginów…") : tr("Aktualizuję pluginy…")
    }

    static func endTitle(_ items: [AIToolsQueueItem], wasStopped: Bool) -> String {
        if items.allSatisfy(\.isUpdated) { return tr("Pluginy zaktualizowane") }
        return wasStopped ? tr("Aktualizacja pluginów zatrzymana") : tr("Nie wszystko się zaktualizowało")
    }

    /// The counts of what was updated, what ended in another way and what never started.
    static func summary(_ items: [AIToolsQueueItem]) -> String {
        let updated = items.count(where: \.isUpdated)
        let notStarted = items.count(where: \.isNotStarted)
        let other = items.count - updated - notStarted
        return [
            trf("Zaktualizowane: %@", "\(updated)"),
            other > 0 ? trf("Do sprawdzenia: %@", "\(other)") : nil,
            notStarted > 0 ? trf("Nie zaczęte: %@", "\(notStarted)") : nil,
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    /// `nil` when no plugin is known to have changed.
    static func sessionHint(_ items: [AIToolsQueueItem]) -> String? {
        guard items.contains(where: \.hasChanged) else { return nil }
        return tr("Otwarte sesje Claude Code jeszcze nie widzą zmian. Wpisz w nich /reload-plugins albo zacznij nową sesję.")
    }

    static func badge(_ state: AIToolsQueueState) -> AIToolsSourceBadge {
        switch state {
        case .waiting: .init(text: tr("Czeka na swoją kolej"), variant: .neutral)
        case .running: .init(text: tr("Właśnie aktualizuję"), variant: .inProgress)
        case .held, .ended(.notStarted): .init(text: tr("Nie zaczęto"), variant: .neutral)
        case .ended(.ended(let outcome, _)):
            switch outcome {
            case .updated: .init(text: tr("Zaktualizowano"), variant: .success)
            case .unchanged: .init(text: tr("Wersja bez zmian"), variant: .attention)
            case .otherTarget: .init(text: tr("Inna niż w podglądzie"), variant: .attention)
            case .failed: .init(text: tr("Aktualizacja nieudana"), variant: .danger)
            case .unconfirmed: .init(text: tr("Stan niepotwierdzony"), variant: .attention)
            }
        }
    }

    /// The sentence under the name; `nil` while there is nothing to say yet.
    static func sentence(_ item: AIToolsQueueItem) -> String? {
        switch item.state {
        case .waiting, .running: nil
        case .held(let hold): text(hold)
        case .ended(.notStarted(let block)): text(block)
        case .ended(.ended(let outcome, let command)): text(outcome, command, item.plan)
        }
    }

    // MARK: - Not started

    static func text(_ hold: AIToolsQueueHold) -> String {
        switch hold {
        case .cancelled:
            tr("Nie zaczęłam, bo aktualizacja została wcześniej zatrzymana.")
        case .sharedCatalogUnknown:
            tr("Nie zaczęłam, bo po poprzednim pluginie nie wiem, w jakim stanie jest ich wspólny katalog.")
        case .notAllowedInBatch:
            tr("Nie zaczęłam, bo nie wszystko w tym pluginie dało się sprawdzić. Zaktualizuję go tylko osobno.")
        }
    }

    static func text(_ block: AIToolsExecutionBlock) -> String {
        switch block {
        case .stopped:
            tr("Zatrzymane, zanim uruchomiłam polecenie.")
        case .alreadyRunning:
            tr("Inna aktualizacja tego pluginu jeszcze trwa, więc drugiej nie zaczęłam.")
        case .noCommand:
            tr("Nie znalazłam polecenia claude, więc niczego nie uruchomiłam.")
        case .stateUnreadable:
            tr("Tuż przed startem nie udało mi się odczytać danych pluginu, więc niczego nie uruchomiłam.")
        case .changed(let differences) where differences == [.nothingToPlan]:
            tr("Tuż przed startem nie było już czego aktualizować, więc niczego nie uruchomiłam.")
        case .changed(let differences):
            trf("Od podglądu coś się zmieniło: %@. Niczego nie uruchomiłam. Otwórz podgląd jeszcze raz.",
                differences.map(name).joined(separator: ", "))
        case .needsConsent:
            tr("Ta aktualizacja wymaga zgody, której nie mam. Niczego nie uruchomiłam. Otwórz podgląd jeszcze raz.")
        case .refused(let refusal):
            AIToolsUpdateText.text(refusal)
        case .startNotSaved:
            tr("Nie udało mi się zapisać, że zaczynam, więc niczego nie uruchomiłam.")
        case .earlierChangeOpen:
            tr("Nie wiem jeszcze, jak skończyła się wcześniejsza zmiana, więc nowej nie zaczęłam. Sprawdzę to przy następnym uruchomieniu Wegi.")
        }
    }

    private static func name(_ difference: AIToolsPlanDifference) -> String {
        switch difference {
        case .nothingToPlan: tr("nie ma już aktualizacji")
        case .plugin: tr("sam plugin")
        case .scope: tr("jego zakres")
        case .source: tr("jego źródło")
        case .installed: tr("zainstalowana wersja")
        case .candidate: tr("wersja w katalogu")
        case .changes: tr("lista zmian")
        }
    }

    // MARK: - Ended

    static func text(
        _ outcome: AIToolsOperationOutcome, _ command: AIToolsCommandEnd, _ plan: AIToolsOperationPlan
    ) -> String {
        if outcome == .unchanged, command == .done {
            return trf("Claude Code zgłosił, że się udało, ale wersja się nie zmieniła. Nadal masz %@.",
                       AIToolsUpdateText.installed(plan))
        }
        return [text(command, after: outcome), text(outcome, plan)].compactMap { $0 }.joined(separator: " ")
    }

    private static func text(_ outcome: AIToolsOperationOutcome, _ plan: AIToolsOperationPlan) -> String {
        switch outcome {
        case .updated: trf("Masz teraz %@.", AIToolsUpdateText.candidate(plan))
        case .unchanged: trf("Nadal masz %@.", AIToolsUpdateText.installed(plan))
        case .otherTarget: tr("Zainstalowana jest teraz inna wersja niż ta z podglądu.")
        case .failed: tr("Plugin nie został zaktualizowany.")
        case .unconfirmed: tr("Nie umiem potwierdzić, co jest teraz zainstalowane. Sprawdź to w Claude Code, w menu /plugin.")
        }
    }

    /// `nil` when the command ended well and the outcome already says so.
    private static func text(_ command: AIToolsCommandEnd, after outcome: AIToolsOperationOutcome) -> String? {
        switch command {
        case .done: outcome == .updated || outcome == .otherTarget ? nil : tr("Claude Code zgłosił, że się udało.")
        case .failed: tr("Claude Code zgłosił błąd.")
        case .unexpectedAnswer: tr("Claude Code odpowiedział inaczej, niż się spodziewałam.")
        case .tooLong: tr("Aktualizacja trwała za długo, więc ją przerwałam.")
        case .stopped: tr("Polecenie zostało zatrzymane.")
        case .couldNotStart: tr("Nie udało mi się uruchomić polecenia claude.")
        }
    }
}

private extension AIToolsQueueItem {
    var isUpdated: Bool {
        if case .ended(.ended(.updated, _)) = state { true } else { false }
    }

    var hasChanged: Bool {
        if case .ended(.ended(.otherTarget, _)) = state { true } else { isUpdated }
    }

    var isNotStarted: Bool {
        switch state {
        case .held, .ended(.notStarted), .waiting: true
        case .running, .ended(.ended): false
        }
    }
}
