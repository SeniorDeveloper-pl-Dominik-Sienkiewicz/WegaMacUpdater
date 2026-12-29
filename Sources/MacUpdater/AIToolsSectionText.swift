import Foundation
import MacUpdaterCore

struct AIToolsBand: Equatable {
    let summary: String
    let isScanning: Bool
    let hasButton: Bool
}

struct AIToolsWarning: Equatable {
    let title, message: String
}

struct AIToolsEmptyState: Equatable {
    enum Action: Equatable { case checkAgain, openSettings }
    let title, message: String
    let action: Action
}

/// The rules of the section as a whole; `AIToolsView` only draws them.
enum AIToolsSectionText {
    static var title: String { tr("Narzędzia AI") }
    static var checkAgain: String { tr("Sprawdź ponownie") }
    static var openSettings: String { tr("Otwórz ustawienia") }

    /// What the band says about a list. A part with the count zero is left out.
    static func summary(_ result: AIToolsCheckResult, rules: [String: UpdatePolicyEntry] = [:]) -> String {
        let newer = result.plugins.count { $0.isNewer(after: rules) }
        let attention = result.attentionCount
        return [
            trp("%@ pluginów", result.plugins.count),
            newer > 0 ? trf("%@ z nowszą wersją", "\(newer)") : nil,
            attention > 0 ? trp("%@ wymaga uwagi", attention) : nil,
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    /// `nil` for a state without a band. Choose by `section`: a result may be left over in a
    /// state that shows none of it.
    static func band(
        _ section: AIToolsStore.Section, result: AIToolsCheckResult?, age: AIToolsStore.Age, isChecking: Bool,
        now: Date, calendar: Calendar = .current, rules: [String: UpdatePolicyEntry] = [:]
    ) -> AIToolsBand? {
        switch section {
        case .firstRead:
            return AIToolsBand(summary: tr("Czytam dane Claude Code…"), isScanning: true, hasButton: true)
        case .zeroPlugins:
            // The button stands below, with the text of the state.
            return AIToolsBand(summary: tr("0 pluginów Claude Code zainstalowanych dla Ciebie"),
                               isScanning: isChecking, hasButton: false)
        case .list:
            guard let result else { return nil }
            let line = age == .current
                ? summary(result, rules: rules)
                : trf("Poprzedni wynik z %@ · %@",
                      AIToolsDates.moment(result.checkedAt, now: now, calendar: calendar),
                      trp("%@ pluginów Claude Code", result.plugins.count))
            return AIToolsBand(summary: line, isScanning: isChecking, hasButton: true)
        case .off, .notFound, .noPermission, .damaged:
            return nil
        }
    }

    /// Only a failed read warns over its previous result; one restored at launch does not.
    static func warning(
        age: AIToolsStore.Age, result: AIToolsCheckResult?, now: Date, calendar: Calendar = .current
    ) -> AIToolsWarning? {
        guard case .afterFailure(let failure) = age, let result else { return nil }
        let shown = trf("Pokazuję wynik z %@. Mógł się zmienić.",
                        AIToolsDates.moment(result.checkedAt, now: now, calendar: calendar))
        return AIToolsWarning(title: tr("Nie udało się teraz odczytać danych Claude Code"),
                              message: "\(shown) \(cause(failure))")
    }

    /// The screen of a state without a list; `nil` for the list and the first read.
    static func emptyState(_ section: AIToolsStore.Section, result: AIToolsCheckResult?) -> AIToolsEmptyState? {
        switch section {
        case .list, .firstRead:
            return nil
        case .zeroPlugins:
            let message = [
                tr("Znalazłam Claude Code, ale nie ma w nim pluginów zainstalowanych dla Ciebie."),
                result.flatMap { AIToolsPluginListText.otherScopes($0, withoutList: true) },
            ]
            .compactMap { $0 }
            .joined(separator: " ")
            return AIToolsEmptyState(title: tr("Nie masz jeszcze pluginów"), message: message, action: .checkAgain)
        case .notFound:
            return AIToolsEmptyState(
                title: tr("Nie znalazłam Claude Code"),
                message: tr("Nie widzę jego danych na tym Macu. Sprawdzanie aplikacji działa jak zwykle."),
                action: .checkAgain)
        case .noPermission:
            return AIToolsEmptyState(title: tr("Nie mam dostępu do danych Claude Code"),
                                     message: cause(.noPermission), action: .checkAgain)
        case .damaged:
            return AIToolsEmptyState(title: tr("Nie umiem odczytać danych Claude Code"),
                                     message: cause(.damagedData), action: .checkAgain)
        case .off:
            return AIToolsEmptyState(
                title: tr("Nie sprawdzam narzędzi AI"),
                message: tr("Sprawdzanie narzędzi AI jest wyłączone w ustawieniach. Niczego tu nie czytam i nic stąd nie wlicza się do liczników."),
                action: .openSettings)
        }
    }

    /// Every state but a resting list draws Wega: in the sniffing band or above its own text.
    static func hidesCompanion(_ section: AIToolsStore.Section, isChecking: Bool) -> Bool {
        section != .list || isChecking
    }

    /// The selection, unless the list no longer shows its plugin.
    static func keptSelection(
        _ selection: AIToolsPluginID?, section: AIToolsStore.Section, result: AIToolsCheckResult?
    ) -> AIToolsPluginID? {
        guard section == .list, result?.plugins.contains(where: { $0.id == selection }) == true else { return nil }
        return selection
    }

    /// What VoiceOver hears when a refresh ends: the text at its catalog. A stopped one says
    /// nothing, and neither does a state that only disappears.
    static func announcement(
        from before: [String: AIToolsRefreshState], in context: AIToolsRefreshContext, catalogs: [AIToolsCatalog],
        now: Date
    ) -> String? {
        let ended = catalogs.first { catalog in
            guard before[catalog.name] == .running, case .ended(let outcome) = context.refreshes[catalog.name] else {
                return false
            }
            return outcome != .stopped
        }
        return ended.map { AIToolsCatalogText.control(for: $0, in: context, now: now).text }
    }

    /// The same sentence on the screen of the cause and in the warning over a previous result.
    private static func cause(_ failure: AIToolsCheckFailure) -> String {
        switch failure {
        case .noPermission:
            tr("macOS nie pozwala mi czytać folderu ~/.claude. Sprawdź uprawnienia tego folderu.")
        case .damagedData:
            tr("Lista pluginów jest uszkodzona albo zapisana w formacie, którego nie znam. Niczego w niej nie zmieniłam.")
        }
    }
}

extension AIToolsStore {
    /// What the catalog card and the details panel need to know about refreshing.
    var refreshContext: AIToolsRefreshContext {
        AIToolsRefreshContext(commandFound: isCommandFound, isCurrent: age == .current, refreshes: refreshes,
                              resultDate: result?.checkedAt)
    }
}
