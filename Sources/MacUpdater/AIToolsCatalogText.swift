import Foundation
import MacUpdaterCore

/// What the catalog card and the details panel both know about refreshing.
struct AIToolsRefreshContext {
    let commandFound, isCurrent: Bool
    let refreshes: [String: AIToolsRefreshState]
}

/// The refresh button of one catalog and the text that stands at it.
struct AIToolsRefreshControl: Equatable {
    enum Action: Equatable { case stop, refresh, tryAgain }
    let action: Action
    let isEnabled: Bool
    let text: String
    /// The tooltip while another catalog is being refreshed.
    let help: String?
    /// The text tells of something that went wrong.
    let isProblem: Bool
}

struct AIToolsRefreshConfirmation {
    let title, explanation: String
    let rows: [String]
    let confirmTitle: String
}

enum AIToolsCatalogContent: Equatable {
    /// No known catalog, so no card.
    case hidden
    case unreadableList
    case catalogs([AIToolsCatalog])
}

enum AIToolsCatalogText {
    static var title: String { tr("Katalogi") }
    static var caption: String { tr("Stąd Claude Code bierze pluginy. Porównuję z kopią zapisaną na tym Macu.") }
    static var unreadableList: String { tr("Nie umiem odczytać listy katalogów Claude Code.") }

    static func content(of result: AIToolsCheckResult) -> AIToolsCatalogContent {
        guard result.isCatalogListReadable else { return .unreadableList }
        guard !result.catalogs.isEmpty else { return .hidden }
        return .catalogs(result.catalogs.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }

    /// The source as it is displayed; `nil` when it is unknown.
    static func source(of catalog: AIToolsCatalog) -> String? {
        catalog.kind == .folder ? tr("Folder na tym Macu") : catalog.source
    }

    /// The line under the name. For an unknown source it says what is unknown.
    static func sourceLine(for catalog: AIToolsCatalog) -> String {
        source(of: catalog) ?? "\(tr("Źródło")): \(tr("Nie ustalono"))"
    }

    static func control(for catalog: AIToolsCatalog, in context: AIToolsRefreshContext, now: Date) -> AIToolsRefreshControl {
        let own = context.refreshes[catalog.name]
        let line = status(of: catalog, after: own, commandFound: context.commandFound, now: now)
        func control(_ action: AIToolsRefreshControl.Action, enabled: Bool, help: String? = nil) -> AIToolsRefreshControl {
            AIToolsRefreshControl(action: action, isEnabled: enabled, text: line.text, help: help, isProblem: line.isProblem)
        }
        if own == .running { return control(.stop, enabled: true) }
        if catalog.refreshBlock != nil || !context.commandFound || !context.isCurrent {
            return control(.refresh, enabled: false)
        }
        if let other = context.refreshes.filter({ $0.value == .running }).keys.min() {
            return control(.refresh, enabled: false, help: trf("Poczekaj, aż skończę odświeżać katalog %@.", other))
        }
        if case .ended(let outcome) = own, failure(outcome) != nil { return control(.tryAgain, enabled: true) }
        return control(.refresh, enabled: true)
    }

    /// Why the button cannot be pressed, for its tooltip and VoiceOver; `nil` for a button that can.
    /// `previousResultDate` is when the shown result was checked.
    static func disabledReason(
        for catalog: AIToolsCatalog, in context: AIToolsRefreshContext, previousResultDate: Date?, now: Date
    ) -> String? {
        let control = control(for: catalog, in: context, now: now)
        guard !control.isEnabled else { return nil }
        if let help = control.help { return help }
        let onlyTheResultIsOld = catalog.refreshBlock == nil && context.commandFound && !context.isCurrent
        if onlyTheResultIsOld, let previousResultDate {
            return trf("Wynik z %@.", AIToolsDates.moment(previousResultDate, now: now))
        }
        return control.text
    }

    static func buttonTitle(_ action: AIToolsRefreshControl.Action) -> String {
        switch action {
        case .stop: tr("Zatrzymaj")
        case .refresh: tr("Odśwież katalog…")
        case .tryAgain: tr("Spróbuj ponownie…")
        }
    }

    static func confirmation(for catalog: AIToolsCatalog) -> AIToolsRefreshConfirmation {
        // Only a Git clone is known to come from the listed address.
        let address = catalog.isCopyGitClone ? catalog.source : nil
        let download = address.map { trf("Uruchomię Claude Code, a on pobierze katalog z %@.", $0) }
            ?? tr("Uruchomię Claude Code, a on pobierze ten katalog z jego źródła.")
        return AIToolsRefreshConfirmation(
            title: trf("Odświeżyć katalog %@?", catalog.name),
            explanation: download,
            rows: [
                tr("Zmieni się zapisana kopia tego katalogu. Ja nie zmienię żadnego zainstalowanego pluginu."),
                tr("Później Claude Code może sam pobrać pliki nowszych wersji, a przy włączonej auto-aktualizacji także je zainstalować."),
            ],
            confirmTitle: tr("Odśwież katalog")
        )
    }

    /// The text at the catalog. Another refresh and a previous result do not change it.
    private static func status(
        of catalog: AIToolsCatalog, after own: AIToolsRefreshState?, commandFound: Bool, now: Date
    ) -> (text: String, isProblem: Bool) {
        if own == .running { return (tr("Odświeżam katalog…"), false) }
        switch catalog.refreshBlock {
        case .folderOnThisMac:
            return (tr("Ten katalog to folder na tym Macu, więc nie ma czego pobierać."), false)
        case .nameNotAccepted:
            return (tr("Nazwa tego katalogu ma znaki, których nie przekażę do polecenia."), false)
        case nil:
            break
        }
        // Without a command the outcome of an earlier refresh gives way to that reason.
        var outcome: AIToolsRefreshOutcome?
        if !commandFound {
            outcome = .noCommand
        } else if case .ended(let ended) = own {
            outcome = ended
        }
        if let outcome, let failure = failure(outcome) {
            guard failure.leavesCatalog, catalog.isReadable, let copiedAt = catalog.copiedAt else { return (failure.text, true) }
            let stays = trf("Zostaje katalog z %@.", AIToolsDates.moment(copiedAt, now: now))
            return ("\(failure.text) \(stays)", true)
        }
        if !catalog.isReadable { return (tr("Nie umiem odczytać tego katalogu"), true) }
        let date = catalog.copiedAt.map { trf("Katalog z %@", AIToolsDates.withAge($0, now: now)) }
        return (date ?? tr("Data katalogu: Nie ustalono"), false)
    }

    /// What a refresh that failed says, and whether the saved copy is then worth naming;
    /// `nil` for an outcome that leaves no text.
    private static func failure(_ outcome: AIToolsRefreshOutcome) -> (text: String, leavesCatalog: Bool)? {
        switch outcome {
        case .done, .stopped:
            nil
        case .unreachable:
            (tr("Nie udało się odświeżyć katalogu. Sprawdź sieć i dostęp do źródła."), true)
        case .tooLong:
            (tr("Odświeżanie trwało za długo, więc je przerwałam."), true)
        case .unknownCatalog:
            (tr("Claude Code nie zna tego katalogu."), false)
        case .unexpectedAnswer:
            (tr("Claude Code odpowiedział inaczej, niż się spodziewałam."), true)
        case .noCommand:
            (tr("Nie znalazłam polecenia claude, więc nie odświeżę katalogu."), true)
        }
    }
}
