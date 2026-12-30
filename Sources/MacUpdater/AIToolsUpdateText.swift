import Foundation
import MacUpdaterCore

/// Changes of one part and one kind, as the preview lists them.
struct AIToolsUpdateChangeGroup: Equatable {
    let title: String
    let names: [String]
    /// How many further names are left out.
    let hidden: Int
    /// Why the group matters; only new or changed hooks and servers have one, and stand as a warning.
    let warning: String?
}

/// What the preview of an update says. Names come from other programs, so they pass `plain(_:)`.
enum AIToolsUpdateText {
    static let nameLimit = 80
    /// Of a group that is no warning; a warning lists everything the user agrees to.
    static let listLimit = 6

    /// `text` on one line, without invisible characters that could disguise it, and cut to `nameLimit`.
    static func plain(_ text: String) -> String {
        let scalars = text.unicodeScalars
        let visible = scalars.prefix(nameLimit).map { scalar -> Character in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned: "\u{FFFD}"
            default: Character(scalar)
            }
        }
        return String(visible) + (scalars.count > nameLimit ? "…" : "")
    }

    /// One line of other people's text, whole: tabs become spaces and every character that cannot
    /// be seen, only looks like a space or changes the direction is replaced by its code, such as ⟨U+202E⟩.
    static func visible(_ line: String) -> String {
        var result = String.UnicodeScalarView()
        var previous: Unicode.Scalar?
        for scalar in line.unicodeScalars {
            defer { previous = scalar }
            if scalar == "\t" {
                result.append(contentsOf: "    ".unicodeScalars)
            } else if isHidden(scalar, after: previous) {
                let code = String(scalar.value, radix: 16, uppercase: true)
                let padding = String(repeating: "0", count: max(0, 4 - code.count))
                result.append(contentsOf: "⟨U+\(padding)\(code)⟩".unicodeScalars)
            } else {
                result.append(scalar)
            }
        }
        return String(result)
    }

    /// `visible(_:)` line by line, keeping the line breaks.
    static func visibleLines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { visible(String($0)) }
            .joined(separator: "\n")
    }

    private static func isHidden(_ scalar: Unicode.Scalar, after previous: Unicode.Scalar?) -> Bool {
        // U+FE0F picks the emoji look of the symbol before it, and does nothing elsewhere.
        if scalar == "\u{FE0F}", let previous, !previous.isASCII, previous.properties.isEmoji { return false }
        // Braille with no dot.
        if scalar == "\u{2800}" { return true }
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned: return true
        case .spaceSeparator: return scalar != " "
        default: return scalar.properties.isDefaultIgnorableCodePoint
        }
    }

    // MARK: - The sheet

    static func title(_ preview: AIToolsUpdatePreview) -> String {
        guard preview.entries.count == 1, let entry = preview.entries.first else {
            if !preview.plans.isEmpty { return tr("Zaktualizować wybrane pluginy?") }
            let isEachAlone = preview.entries.allSatisfy { if case .onlyAlone = $0.finding { true } else { false } }
            return isEachAlone ? tr("Te pluginy aktualizuję tylko pojedynczo") : tr("Nie zaktualizuję wybranych pluginów")
        }
        let name = plain(entry.plugin.name)
        return preview.plans.isEmpty ? trf("Nie zaktualizuję pluginu %@", name) : trf("Zaktualizować plugin %@?", name)
    }

    static var explanation: String {
        tr("Uruchomię Claude Code, a on pobierze najnowszą wersję, jaką znajdzie. Nie gwarantuję, że będzie to dokładnie ta z podglądu. Nie ma też drogi powrotnej do obecnej wersji.")
    }

    static func confirmTitle(_ preview: AIToolsUpdatePreview) -> String {
        let count = preview.plans.count
        guard preview.entries.count > 1, count > 0 else { return tr("Aktualizuj") }
        return trf("Aktualizuj: %@", trp("%@ pluginów", count))
    }

    // MARK: - One plugin

    static func rows(for plan: AIToolsOperationPlan) -> [AIToolsDetailsRow] {
        [
            AIToolsDetailsRow(label: tr("Wersja"), value: "\(installed(plan)) → \(candidate(plan))"),
            AIToolsDetailsRow(label: tr("Zakres"), value: scope(plan.identity.scope)),
            AIToolsDetailsRow(label: tr("Katalog"), value: plain(plan.identity.catalog)),
            AIToolsDetailsRow(label: tr("Źródło"), value: source(plan.source)),
        ]
    }

    /// Why the plugin is not updated from here; `nil` for one that can be.
    static func obstacle(_ finding: AIToolsUpdatePreview.Finding) -> String? {
        switch finding {
        case .planned: nil
        case .refused(_, let refusal): text(refusal)
        case .onlyAlone(_, .unverifiedChanges): tr("Nie można zweryfikować zmian, więc aktualizuję go tylko osobno.")
        case .onlyAlone(_, .uncheckedEdits): tr("Nie umiem sprawdzić, czy jego pliki były zmieniane, więc aktualizuję go tylko osobno.")
        case .nothingToUpdate: tr("Nie ma teraz czego aktualizować. Katalog nie podaje innej wersji, którą mogę zaproponować.")
        case .unreadable: tr("Nie udało mi się teraz odczytać danych tego pluginu, więc go nie aktualizuję. Spróbuj jeszcze raz.")
        }
    }

    /// `nil` when the offered version is known to be the newer one.
    static func orderNote(for plan: AIToolsOperationPlan) -> String? {
        let compared = AIToolsComparator.compare(
            [plan.installed], with: .offers(plan.candidate, from: plan.evidence.source ?? .catalogEntryVersion),
            catalogDate: plan.evidence.catalogDate
        )
        guard compared.comparison != .newer else { return nil }
        return tr("Katalog podaje coś innego, niż masz, ale nie umiem powiedzieć, czy to nowsza wersja.")
    }

    static func changeGroups(_ changes: AIToolsContentChanges) -> [AIToolsUpdateChangeGroup] {
        let parts: [AIToolsContentChange.Part] = [.hook, .mcpServer, .script, .tool, .instruction, .access]
        let groups = parts.flatMap { part in
            AIToolsContentChange.Kind.allCases.compactMap { kind -> AIToolsUpdateChangeGroup? in
                let names = changes.changes.filter { $0.part == part && $0.kind == kind }.map { plain($0.name) }
                guard !names.isEmpty else { return nil }
                let reason = kind == .removed ? nil : warning(about: part)
                let shown = reason == nil ? Array(names.prefix(listLimit)) : names
                return AIToolsUpdateChangeGroup(
                    title: title(part, kind), names: shown, hidden: names.count - shown.count, warning: reason
                )
            }
        }
        return groups.filter { $0.warning != nil } + groups.filter { $0.warning == nil }
    }

    static var noChanges: String {
        tr("Nie widzę zmian w hookach, serwerach MCP, skryptach, narzędziach, instrukcjach ani dostępach.")
    }

    static var unverifiedTitle: String { tr("Nie można zweryfikować zmian") }

    static func unverifiedMessage(_ changes: AIToolsContentChanges) -> String {
        changes.changes.isEmpty
            ? tr("Nie wiem, co ta aktualizacja zmieni. Może przynieść nowe hooki i serwery MCP.")
            : tr("Pokazuję tylko to, co udało mi się porównać. Reszta może zawierać nowe hooki i serwery MCP.")
    }

    static var uncheckedEditsTitle: String { tr("Nie wiem, czy pliki pluginu były zmieniane") }

    /// The 14 days are what Claude Code's documentation says, neither a promise of Wega nor a way back.
    static var uncheckedEditsMessage: String {
        tr("Nie umiem tego sprawdzić. Jeśli ktoś je zmieniał, nowa wersja nie będzie miała tych zmian. Według dokumentacji Claude Code folder poprzedniej wersji zostaje na dysku jeszcze co najmniej 14 dni.")
    }

    static func consent(_ point: AIToolsConsentPoint, for plan: AIToolsOperationPlan) -> String {
        switch point {
        case .hooks where plan.changes.isComplete: tr("Zgadzam się na te hooki")
        case .hooks: tr("Zgadzam się na wszystkie zmiany, także na hooki i to, czego nie widać")
        case .uncheckedEdits: tr("Zgadzam się, że moje zmiany w plikach mogą nie przejść do nowej wersji")
        }
    }

    /// Below several plugins, where one missing consent holds all of them.
    static var allConsentsNeeded: String { tr("Zacznę dopiero, gdy zaznaczysz wszystkie zgody. Plugin, na który się nie zgadzasz, odznacz na liście.") }

    static func hidden(_ count: Int) -> String { trf("i jeszcze: %@", "\(count)") }

    // MARK: - Refusals

    static func text(_ refusal: AIToolsRefusal) -> String {
        switch refusal {
        case .managedScope:
            tr("Tym pluginem zarządza Twoja organizacja, więc go nie ruszam. O aktualizację zapytaj jej administratora.")
        case .otherScope:
            tr("Aktualizuję tylko pluginy zainstalowane dla Ciebie we wszystkich projektach, a ten ma inny zakres. Zrobisz to w Claude Code, w menu /plugin.")
        case .nameNotAccepted:
            tr("Nazwa pluginu albo jego katalogu ma znaki, których nie przekażę do polecenia. Zaktualizujesz go w Claude Code, w menu /plugin.")
        case .sourceUnknown:
            tr("Nie umiem potwierdzić, skąd pochodzi ten plugin albo czego wymaga jego źródło, więc go nie aktualizuję. Jego katalog sprawdzisz w Claude Code, w menu /plugin.")
        case .sourceConflict:
            tr("Ustawienia Claude Code podają dla tego pluginu dwa różne źródła. Nie zgaduję, które jest właściwe. Sprawdź katalogi w Claude Code, w menu /plugin.")
        case .installUnknown:
            tr("Nie umiem potwierdzić, która wersja jest zainstalowana, więc jej nie aktualizuję. Zrobisz to w Claude Code, w menu /plugin.")
        case .localChanges:
            tr("Pliki tego pluginu zmieniły się po instalacji, a aktualizacja mogłaby te zmiany usunąć. Zachowaj, co potrzebne, i zaktualizuj go w Claude Code, w menu /plugin.")
        case .vendorDemandsCommand:
            tr("Ten plugin wymaga uruchomienia polecenia dostawcy, a ja takich poleceń nie uruchamiam. Zdecydujesz o tym w Claude Code, w menu /plugin.")
        case .vendorDemandsCredentials:
            tr("Źródło tego pluginu wymaga danych logowania, a ja o nie nie pytam i ich nie przekazuję. Zaktualizujesz go w Claude Code, w menu /plugin.")
        }
    }

    // MARK: - Values

    static func installed(_ plan: AIToolsOperationPlan) -> String {
        let revision = plan.installed.revision.map(AIToolsDetailsText.short)
        guard let version = plan.installed.version.map(plain) else { return revision ?? tr("Nie ustalono") }
        guard case .revision = plan.candidate, let revision else { return version }
        return "\(version) (\(revision))"
    }

    static func candidate(_ plan: AIToolsOperationPlan) -> String {
        switch plan.candidate {
        case .version(let version): plain(version)
        case .revision(let revision): AIToolsDetailsText.short(revision)
        }
    }

    private static func scope(_ scope: AIToolsScope) -> String {
        switch scope {
        case .user: tr("Dla Ciebie, we wszystkich projektach")
        case .project: tr("Dla jednego projektu")
        case .local: tr("Dla Ciebie, w jednym projekcie")
        case .managed: tr("Ustawiony przez organizację")
        case .other: tr("Nie ustalono")
        }
    }

    private static func source(_ source: AIToolsCatalogSource) -> String {
        source.kind == .folder ? tr("Folder na tym Macu") : source.address.map(plain) ?? tr("Nie ustalono")
    }

    private static func warning(about part: AIToolsContentChange.Part) -> String? {
        switch part {
        case .hook: tr("Hooki Claude Code uruchamia sam, w wybranych chwilach pracy.")
        case .mcpServer: tr("Serwer MCP daje Claude Code narzędzia i może łączyć się z siecią.")
        case .script, .tool, .instruction, .access: nil
        }
    }

    private static func title(_ part: AIToolsContentChange.Part, _ kind: AIToolsContentChange.Kind) -> String {
        let name = switch part {
        case .hook: tr("Hooki")
        case .mcpServer: tr("Serwery MCP w pluginie")
        case .script: tr("Skrypty w pluginie")
        case .tool: tr("Narzędzia")
        case .instruction: tr("Instrukcje dla Claude")
        case .access: tr("Dostępy pluginu")
        }
        return switch kind {
        case .added: trf("%@: nowe", name)
        case .changed: trf("%@: zmienione", name)
        case .removed: trf("%@: usunięte", name)
        }
    }
}
