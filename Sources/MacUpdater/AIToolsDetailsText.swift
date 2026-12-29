import Foundation
import MacUpdaterCore

/// What the details panel says about a plugin. A value the check result does not hold is never guessed.
enum AIToolsDetailsText {
    /// The one sentence under the chip. Over a previous result it starts with the time of that result.
    static func sentence(for plugin: AIToolsPlugin, result: AIToolsCheckResult, isCurrent: Bool, now: Date,
                         calendar: Calendar = .current) -> String {
        let text = reason(for: plugin) ?? comparisonSentence(plugin, now: now, calendar: calendar)
        guard !isCurrent else { return text }
        let checked = AIToolsDates.moment(result.checkedAt, now: now, calendar: calendar)
        return "\(trf("Wynik z %@.", checked)) \(text)"
    }

    /// Why the plugin needs attention, or `nil` when it does not.
    static func reason(for plugin: AIToolsPlugin) -> String? {
        if case .incomplete = plugin.id { return incompleteEntryReason }
        switch plugin.comparison {
        case .equal, .newer, .older: return nil
        case .notComparable(let why): return notComparableReason(why, plugin)
        case .noData(let why): return noDataReason(why, plugin)
        }
    }

    // MARK: - Sentences of a comparison

    private static func comparisonSentence(_ plugin: AIToolsPlugin, now: Date, calendar: Calendar) -> String {
        let date = plugin.evidence.catalogDate.map { AIToolsDates.moment($0, now: now, calendar: calendar) }
        let installed = plugin.installedVersion
        let offered = offeredValue(plugin)
        switch plugin.comparison {
        case .newer:
            guard let installed, let offered else { break }
            guard let date else { return trf("Masz %@, a w katalogu jest %@.", installed, offered) }
            return trf("Masz %@, a w katalogu z %@ jest %@.", installed, date, offered)
        case .older:
            guard let installed, let offered else { break }
            guard let date else { return trf("Masz %@, a w katalogu jest %@. Nie proponuję cofania wersji.", installed, offered) }
            return trf("Masz %@, a w katalogu z %@ jest %@. Nie proponuję cofania wersji.", installed, date, offered)
        case .equal:
            return equalSentence(plugin, date: date)
        case .notComparable, .noData:
            break
        }
        return unknownValue
    }

    private static func equalSentence(_ plugin: AIToolsPlugin, date: String?) -> String {
        if plugin.evidence.comparedBy != .revision, let version = plugin.installedVersion {
            guard let date else { return trf("Masz %@, tyle samo co w katalogu.", version) }
            return trf("Masz %@, tyle samo co w katalogu z %@.", version, date)
        }
        if let version = plugin.installedVersion {
            guard let date else {
                return trf("Masz %@. Katalog podaje dla tego pluginu tylko rewizję, tę samą co Twoja.", version)
            }
            return trf("Masz %@. Katalog z %@ podaje dla tego pluginu tylko rewizję, tę samą co Twoja.", version, date)
        }
        guard let revision = plugin.installedRevision.map(short) else { return unknownValue }
        guard let date else { return trf("Masz rewizję %@, tę samą co w katalogu.", revision) }
        return trf("Masz rewizję %@, tę samą co w katalogu z %@.", revision, date)
    }

    // MARK: - Attention reasons

    private static var incompleteEntryReason: String {
        tr("Wpis tego pluginu jest niepełny, więc nie wiem, skąd pochodzi.")
    }

    private static func notComparableReason(_ why: AIToolsNotComparableReason, _ plugin: AIToolsPlugin) -> String {
        let installed = plugin.installedVersion
        let revision = plugin.installedRevision.map(short)
        let offered = offeredValue(plugin)
        switch why {
        case .anotherRevision(let coversWholeCatalog):
            let text = installed.map {
                trf("Masz %@, a katalog podaje dla tego pluginu tylko rewizję, inną niż Twoja. Nie widać z niej, która jest nowsza.", $0)
            } ?? tr("Ten plugin nie ma numeru wersji. W katalogu jest inna rewizja niż u Ciebie, ale z samych rewizji nie widać, która jest nowsza.")
            guard coversWholeCatalog else { return text }
            return "\(text) \(tr("Rewizja dotyczy całego katalogu, więc sam plugin mógł się nie zmienić."))"
        case .versionAgainstRevision:
            guard let installed, let offered else { return unknownValue }
            return trf("Masz %@, a w katalogu jest rewizja %@. Nie umiem porównać wersji z rewizją.", installed, offered)
        case .revisionAgainstVersion:
            guard let revision, let offered else { return unknownValue }
            return trf("Masz rewizję %@, a w katalogu jest %@. Nie umiem porównać wersji z rewizją.", revision, offered)
        case .versionsWithoutOrder:
            guard let installed, let offered else { return unknownValue }
            return trf("Masz %@, a w katalogu jest %@. Nie umiem powiedzieć, która jest nowsza.", installed, offered)
        }
    }

    private static func noDataReason(_ why: AIToolsNoDataReason, _ plugin: AIToolsPlugin) -> String {
        let catalog = plugin.catalogName ?? unknownValue
        switch why {
        case .noVersionOnEitherSide:
            return neitherStatesAVersion(catalog)
        case .catalogDamaged:
            guard let version = plugin.installedVersion else {
                return trf("Nie umiem odczytać katalogu %@, więc nie mam z czym porównać.", catalog)
            }
            return trf("Nie umiem odczytać katalogu %@. Widzę zainstalowaną wersję %@, ale nie wiem, czy jest nowsza.", catalog, version)
        case .catalogOutsideProfile:
            return trf("Katalog %@ leży poza folderem ~/.claude, więc go nie otwieram i nie znam jego wersji.", catalog)
        case .pluginNotInCatalog:
            return trf("W katalogu %@ nie ma tego pluginu, więc nie mam z czym porównać.", catalog)
        case .catalogUnknown:
            return trf("Claude Code nie zna katalogu %@, więc nie mam z czym porównać.", catalog)
        case .catalogListDamaged:
            return tr("Nie umiem odczytać listy katalogów Claude Code, więc nie mam z czym porównać.")
        case .pluginUnreadableInCatalog:
            return trf("Nie umiem odczytać tego pluginu w katalogu %@, więc nie mam z czym porównać.", catalog)
        case .catalogStatesNothing:
            guard let version = plugin.installedVersion else { return neitherStatesAVersion(catalog) }
            return trf("Masz %@, a katalog %@ nie podaje wersji, więc nie mam z czym porównać.", version, catalog)
        case .installedVersionUnknown:
            guard let offered = offeredValue(plugin) else { return unknownValue }
            return trf("Nie wiem, którą wersję masz. W katalogu jest %@.", offered)
        case .incompleteEntry:
            return incompleteEntryReason
        case .entriesDifferInVersion:
            return tr("Claude Code ma dla tego pluginu wpisy z różnymi wersjami, więc nie wiem, która działa.")
        case .entriesDifferInRevision:
            return tr("Claude Code ma dla tego pluginu wpisy z różnymi rewizjami, więc nie wiem, która działa.")
        }
    }

    private static func neitherStatesAVersion(_ catalog: String) -> String {
        trf("Ani plugin, ani katalog %@ nie podaje wersji, więc nie mam czego porównać.", catalog)
    }

    // MARK: - Values

    private static var unknownValue: String { tr("Nie ustalono") }

    private static func short(_ revision: String) -> String { String(revision.prefix(12)) }

    private static func offeredValue(_ plugin: AIToolsPlugin) -> String? {
        switch plugin.evidence.offered {
        case .version(let version): version
        case .revision(let revision): short(revision)
        case nil: nil
        }
    }
}
