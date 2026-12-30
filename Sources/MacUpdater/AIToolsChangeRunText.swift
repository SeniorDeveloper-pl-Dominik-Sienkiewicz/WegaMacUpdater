import Foundation
import MacUpdaterCore

/// What the run of one change and its end say. Only a read that found something else than before
/// counts as success.
enum AIToolsChangeRunText {
    // MARK: - Run

    static func title(_ plan: AIToolsChangePlan, at step: AIToolsChangeStep? = nil, isStopping: Bool) -> String {
        if isStopping, canStop(plan, at: step) { return plan.method == .ollama ? tr("Przestaję czekać na Ollamę…") : tr("Zatrzymuję…") }
        let name = AIToolsChangeText.name(plan.item)
        return switch AIToolsChangeText.Request(plan.target) {
        case .update: trf("Aktualizuję %@…", name)
        case .download: trf("Pobieram ponownie %@…", name)
        case .undo: trf("Cofam aktualizację %@…", name)
        }
    }

    static func text(_ step: AIToolsChangeStep?, of plan: AIToolsChangePlan) -> String {
        switch step {
        case nil: tr("Zaraz zacznę. Jeśli trwa inna aktualizacja, czekam na jej koniec.")
        case .checking: tr("Sprawdzam, czy od podglądu nic się nie zmieniło.")
        case .copying: tr("Odkładam kopię tego, co masz teraz.")
        case .changing(let progress?): text(progress)
        case .changing(nil):
            switch plan.method {
            case .ollama: tr("Czekam, aż Ollama pobierze model.")
            case .restore: tr("Przywracam poprzednią zawartość.")
            case .skillsCLI, .git, .uv, .geminiCLI: tr("Robię zmianę.")
            }
        case .verifying: tr("Sprawdzam, co jest teraz zainstalowane.")
        }
    }

    /// How much of the transfer is done, from 0 to 1; `nil` while that cannot be told.
    static func fraction(_ step: AIToolsChangeStep?) -> Double? {
        guard case .changing(let progress?) = step, let total = knownTotal(progress) else { return nil }
        return max(0, Double(progress.completedBytes) / Double(total))
    }

    private static func text(_ progress: AIToolsTransferProgress) -> String {
        guard let total = knownTotal(progress) else {
            return trf("Pobrano %@. Nie wiem, ile jeszcze zostało.", size(progress.completedBytes))
        }
        return trf("Pobrano %@ z %@", size(progress.completedBytes), size(total))
    }

    /// A total below what has already come is no total.
    private static func knownTotal(_ progress: AIToolsTransferProgress) -> Int64? {
        guard let total = progress.totalBytes, total > 0, progress.completedBytes <= total else { return nil }
        return total
    }

    private static func size(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: bytes)
    }

    /// The Skills CLI deletes the old folder before it copies the new one, so once it runs, it runs to its end.
    static func canStop(_ plan: AIToolsChangePlan, at step: AIToolsChangeStep?) -> Bool {
        guard plan.method == .skillsCLI else { return true }
        return switch step {
        case nil, .checking, .copying: true
        case .changing, .verifying: false
        }
    }

    /// What „Zatrzymaj” does not do or may break; `nil` where it simply stops the change.
    static func stopNote(_ plan: AIToolsChangePlan, at step: AIToolsChangeStep? = nil) -> String? {
        switch plan.method {
        case .ollama: tr("„Zatrzymaj” kończy tylko moje czekanie. Ollama może pobierać dalej.")
        case .uv: tr("Zatrzymanie w trakcie wymiany może zepsuć to narzędzie.")
        case .skillsCLI where !canStop(plan, at: step):
            tr("Tej zmiany już nie zatrzymam, bo skill mógłby zostać bez części plików. Poczekaj do końca.")
        case .skillsCLI, .git, .geminiCLI, .restore: nil
        }
    }

    // MARK: - End

    static func badge(_ result: AIToolsChangeResult) -> AIToolsSourceBadge {
        switch result.end {
        case .notStarted: .init(text: tr("Nie zaczęto"), variant: .neutral)
        case .ended(.updated, _): .init(text: done(result.plan), variant: .success)
        case .ended(.unchanged, _): .init(text: tr("Bez zmiany"), variant: .attention)
        case .ended(.otherTarget, _): .init(text: tr("Inna niż w podglądzie"), variant: .attention)
        case .ended(.failed, _): .init(text: tr("Nie udało się"), variant: .danger)
        case .ended(.unconfirmed, _): .init(text: tr("Nie potwierdzono"), variant: .attention)
        }
    }

    private static func done(_ plan: AIToolsChangePlan) -> String {
        switch AIToolsChangeText.Request(plan.target) {
        case .update: tr("Zaktualizowano")
        case .download: tr("Pobrano nową zawartość")
        case .undo: tr("Cofnięto aktualizację")
        }
    }

    static func sentence(_ result: AIToolsChangeResult) -> String {
        switch result.end {
        case .notStarted(let halt): text(halt)
        case .ended(let outcome, let command):
            [text(command, by: result.plan.method, after: outcome), text(outcome, result.plan), retry(outcome, result.plan)]
                .compactMap { $0 }.joined(separator: " ")
        }
    }

    /// An undo that put nothing back leaves its copy where it was.
    private static func retry(_ outcome: AIToolsOperationOutcome, _ plan: AIToolsChangePlan) -> String? {
        guard case .undo = plan.target, outcome == .failed || outcome == .unchanged else { return nil }
        return tr("Możesz spróbować jeszcze raz.")
    }

    /// Only where the previous content was copied aside and something else may be there now.
    static func wayBack(_ result: AIToolsChangeResult) -> String? {
        guard case .ended(let outcome, _) = result.end, result.plan.recovery != nil else { return nil }
        return switch outcome {
        case .updated: tr("Kopię tego, co było przedtem, trzymam przez 7 dni.")
        case .otherTarget, .unconfirmed:
            tr("Mam kopię sprzed tej aktualizacji. Przez 7 dni możesz ją cofnąć na liście skilli.")
        case .unchanged, .failed: nil
        }
    }

    /// What VoiceOver says once the run has ended.
    static func announcement(_ result: AIToolsChangeResult) -> String {
        ["\(AIToolsChangeText.name(result.plan.item)): \(badge(result).text).", sentence(result), wayBack(result), result.note?.text]
            .compactMap { $0 }.joined(separator: " ")
    }

    static func text(_ halt: AIToolsChangeHalt) -> String {
        switch halt {
        case .stopped: tr("Zatrzymane, zanim cokolwiek się zmieniło.")
        case .alreadyRunning: tr("Inna zmiana jeszcze trwa, więc tej nie zaczęłam.")
        case .stateUnreadable: tr("Tuż przed startem nie udało mi się odczytać, co jest zainstalowane, więc niczego nie zmieniłam.")
        case .changed: tr("Od podglądu coś się zmieniło, więc niczego nie ruszyłam. Otwórz podgląd jeszcze raz.")
        case .needsConsent: tr("Ta zmiana wymaga zgody, której nie mam, więc jej nie zaczęłam. Otwórz podgląd jeszcze raz.")
        case .blocked(let block): AIToolsChangeText.text(block)
        case .startNotSaved: tr("Nie udało mi się zapisać, że zaczynam, więc niczego nie zmieniłam.")
        case .earlierChangeOpen: tr("Nie wiem jeszcze, jak skończyła się wcześniejsza zmiana, więc nowej nie zaczęłam. Sprawdzę to przy następnym uruchomieniu Wegi.")
        }
    }

    static func text(_ outcome: AIToolsOperationOutcome, _ plan: AIToolsChangePlan) -> String {
        let isModel = plan.method == .ollama
        switch outcome {
        case .updated:
            guard let candidate = AIToolsChangeText.candidate(plan) else {
                return isModel ? tr("Pod tym tagiem jest teraz inna zawartość niż przedtem.") : tr("Masz teraz co innego niż przedtem.")
            }
            return trf("Masz teraz %@.", candidate)
        case .unchanged:
            if AIToolsChangeText.unknownNow(plan) != nil { return tr("Zostało to, co było przed próbą.") }
            return isModel
                ? tr("Pod tym tagiem jest to samo, co było.")
                : trf("Nadal masz %@.", AIToolsChangeText.installed(plan))
        case .otherTarget:
            return isModel
                ? tr("Pod tym tagiem jest teraz co innego, niż pokazywał podgląd.")
                : tr("Zainstalowana jest teraz inna wersja niż ta z podglądu.")
        case .failed:
            return tr("Nic się nie zmieniło.")
        case .unconfirmed:
            return isModel
                ? tr("Nie umiem potwierdzić, co jest teraz pod tym tagiem.")
                : tr("Nie umiem potwierdzić, co jest teraz zainstalowane.")
        }
    }

    /// `nil` when the change ended well and the outcome already says so.
    private static func text(
        _ command: AIToolsChangeCommandEnd, by method: AIToolsChangeMethod, after outcome: AIToolsOperationOutcome
    ) -> String? {
        let isModel = method == .ollama
        switch command {
        case .done:
            guard outcome != .updated, outcome != .otherTarget, let tool = tool(method) else { return nil }
            return trf("%@ kończy bez błędu.", tool)
        case .failed:
            return tool(method).map { trf("%@ zgłasza błąd.", $0) } ?? tr("Przywracanie kopii się nie udało.")
        case .unexpectedAnswer:
            return tool(method).map { trf("%@ odpowiada inaczej, niż się spodziewałam.", $0) }
                ?? tr("Przywracanie kopii poszło inaczej, niż się spodziewałam.")
        case .tooLong:
            return isModel
                ? tr("Za długo nic się nie działo, więc przestałam czekać. Ollama może pobierać dalej.")
                : tr("Trwało to za długo, więc przerwałam.")
        case .stopped:
            return isModel ? tr("Przestałam czekać. Ollama może pobierać dalej.") : tr("Zmiana została zatrzymana.")
        case .connectionLost:
            return isModel
                ? tr("Połączenie z Ollamą się urwało. Sama nie próbuję drugi raz.")
                : tr("Połączenie się urwało. Sama nie próbuję drugi raz.")
        case .couldNotStart:
            return tool(method).map { trf("Nie udało mi się uruchomić zmiany. Potrzebny program: %@.", $0) }
                ?? tr("Nie udało mi się zacząć przywracania kopii.")
        }
    }

    /// The program that makes the change; `nil` where Wega does it herself.
    private static func tool(_ method: AIToolsChangeMethod) -> String? {
        switch method {
        case .skillsCLI: "Skills CLI"
        case .git: "Git"
        case .uv: "uv"
        case .ollama: "Ollama"
        case .geminiCLI: "Gemini CLI"
        case .restore: nil
        }
    }

    // MARK: - Holding the restored version

    static var holdTitle: String { tr("Trzymaj tę wersję") }

    static func holdHint(_ pin: AIToolsRuleChoice) -> String {
        guard case .pin(let version, _) = pin else { return "" }
        return trf("Mogę zapamiętać regułę, która trzyma %@. Wtedy nie zaproponuję tej aktualizacji ponownie.", AIToolsRuleText.short(version))
    }
}
