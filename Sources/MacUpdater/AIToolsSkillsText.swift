import CryptoKit
import Foundation
import MacUpdaterCore

/// What a read of the skills found. It holds paths of this Mac, which the page never shows.
struct AIToolsSkillsFindings: Sendable {
    struct Found: Sendable {
        let skill: AIToolsSkill
        /// The last component of the chosen project folder that lists the skill.
        var project: String?
    }

    struct Link: Sendable {
        let name: String
        let agent: AIToolsAgent?
        let reason: SkillGroupsCanonicalLocation.Refusal
        var project: String?
    }

    struct Problem: Sendable {
        let place: SkillInventory.Place
        let reason: SkillInventory.Reason
        var project: String?
    }

    var skills: [Found] = []
    var managed: [Found] = []
    /// By the folder of the install.
    var states: [String: AIToolsSkillLocalState] = [:]
    var links: [Link] = []
    var problems: [Problem] = []
    var unreadableCodexCount = 0
    var areCodexPluginsUnreadable = false
    var isInterrupted = false
}

/// The words of the page of skills.
enum AIToolsSkillsText {
    private static let shownFileLimit = 50

    private enum Section: String, CaseIterable {
        case shared, own, plugin, project, managed, links

        var title: String {
            switch self {
            case .shared: tr("Folder wspólny")
            case .own: tr("Foldery agentów")
            case .plugin: tr("Z pluginów")
            case .project: tr("Z Twoich projektów")
            case .managed: tr("Przynoszone przez programy")
            case .links: tr("Dowiązania, które nie dają skilla")
            }
        }
    }

    /// The one origin the places agree on; `nil` when none is known or they differ.
    static func origin(of places: [AIToolsSkill]) -> AIToolsSkillOrigin? {
        var known: [AIToolsSkillOrigin] = []
        for origin in places.compactMap(\.origin) where !known.contains(origin) {
            known.append(origin)
        }
        return known.count == 1 ? known[0] : nil
    }

    static func page(for findings: AIToolsSkillsFindings) -> AIToolsSourcePage {
        let installs = SkillGroups(of: findings.skills.map(\.skill))
        let duplicated = Set(installs.duplicates.flatMap(\.folders))
        var entries: [Section: [AIToolsSourceEntry]] = [:]

        for install in installs.installs {
            let found = findings.skills.filter { $0.skill.folder == install.folder }
            let (section, entry) = entry(
                for: install, found: found, state: findings.states[install.folder],
                isDuplicate: duplicated.contains(install.folder)
            )
            entries[section, default: []].append(entry)
        }

        var seen = Set(installs.installs.map(\.folder))
        for found in findings.managed where seen.insert(found.skill.folder).inserted {
            entries[.managed, default: []].append(managedEntry(for: found.skill))
        }
        let skillCount = entries.values.reduce(0) { $0 + $1.count }
        if !findings.links.isEmpty {
            entries[.links] = findings.links.map(linkEntry)
        }

        return AIToolsSourcePage(
            summary: summary(skillCount: skillCount, findings: findings, duplicated: duplicated.count),
            notes: notes(findings),
            groups: Section.allCases.compactMap { section in
                entries[section].map { list in
                    AIToolsSourceGroup(id: section.rawValue, title: section.title, entries: list.sorted(by: precedes))
                }
            }
        )
    }

    // MARK: - words

    static func words(for origin: AIToolsSkillOrigin?) -> String {
        switch origin {
        case nil: tr("Nie umiem ustalić, skąd pochodzi.")
        case .skillsCLI: tr("Zainstalowany przez Skills CLI.")
        case .plugin(let identity):
            trf("Przyszedł z pluginem %@. Zmienia się razem z nim i nie ma osobnej aktualizacji.", identity.claudeKey)
        case .gitCopy: tr("Leży w Twojej własnej kopii Git.")
        case .copiedFolder: tr("To zwykły skopiowany folder, bez zapisu, skąd pochodzi.")
        }
    }

    static func words(for state: AIToolsSkillLocalState, of origin: AIToolsSkillOrigin?) -> String {
        switch state {
        case .unchanged:
            if case .gitCopy = origin { return tr("Zgadza się z ostatnim commitem.") }
            return tr("Zgadza się z tym, co zapisano przy instalacji.")
        case .changed:
            return tr("Różni się od ostatniego commitu. Listę plików masz niżej.")
        case .noBasis(let reason):
            return words(for: reason)
        }
    }

    private static func words(for reason: AIToolsSkillNoBasis) -> String {
        switch reason {
        case .originUnknown: tr("Bez znanego pochodzenia nie mam z czym go porównać.")
        case .managedByPlugin: tr("Plugin podmienia go w całości, więc nie porównuję go osobno.")
        case .noRecord: tr("Nikt nie zapisał, jak wyglądał na początku, więc nie wiem, czy coś się w nim zmieniło.")
        case .unsupportedRecord: tr("Zapis z instalacji ma formę, której nie znam, więc nie umiem go porównać.")
        case .differsFromRecord:
            tr("Różni się od zapisu z instalacji, ale instalator mógł sam pominąć część plików, więc nie umiem powiedzieć, czy ktoś go zmieniał.")
        case .uncoveredFiles:
            tr("Zapis z instalacji nie obejmuje wszystkich plików, więc nie umiem powiedzieć, czy coś się zmieniło.")
        case .unreadable: tr("Nie udało mi się przeczytać wszystkich jego plików, więc go nie porównałam.")
        case .unsupportedContent:
            tr("Ma w sobie coś, czego nie umiem porównać: za dużo danych, dowiązanie albo nietypowy plik.")
        case .noGit: tr("Do porównania potrzebuję Gita z narzędzi wiersza poleceń Apple, a tu ich nie ma.")
        case .gitFailed: tr("Git nie dał mi odpowiedzi, więc nie mam porównania.")
        case .notCommitted: tr("Nie ma go w ostatnim commicie, więc nie mam z czym go porównać.")
        case .converted: tr("Git przekształca te pliki, więc różnica nie musi oznaczać Twojej zmiany.")
        }
    }

    private static func words(for reason: SkillGroupsCanonicalLocation.Refusal) -> String {
        switch reason {
        case .broken: tr("Dowiązanie prowadzi donikąd.")
        case .cycle: tr("Dowiązania prowadzą w kółko i nigdzie się nie kończą.")
        case .outside: tr("Dowiązanie prowadzi poza foldery, które otwieram.")
        case .unreadable: tr("Nie udało mi się sprawdzić, dokąd prowadzi to dowiązanie.")
        }
    }

    private static func words(for reason: SkillInventory.Reason) -> String {
        switch reason {
        case .brokenLink: tr("Dowiązanie prowadzi donikąd.")
        case .outsideAllowedFolders: tr("To prowadzi poza foldery, które otwieram.")
        case .noPermission: tr("macOS nie pozwala mi tego czytać.")
        case .unreadable: tr("Nie da się tego przeczytać.")
        case .unknownFormat: tr("Jest zapisane w formacie, którego nie znam.")
        case .otherSkillPlaces: tr("Plugin wskazuje też własne miejsca na skille, więc lista może być niepełna.")
        }
    }

    private static func name(of place: SkillInventory.Place) -> String {
        switch place {
        case .entry(let name, let agent): trf("Skill %@ (%@)", name, owner(agent))
        case .folder(let agent): trf("Folder skilli (%@)", owner(agent))
        case .lock: tr("Zapis instalacji Skills CLI")
        case .pluginList: tr("Lista pluginów Claude Code")
        case .plugin(let identity): trf("Plugin %@", identity.claudeKey)
        }
    }

    private static func owner(_ agent: AIToolsAgent?) -> String {
        agent.map(name) ?? tr("folder wspólny")
    }

    private static func name(of agent: AIToolsAgent) -> String {
        switch agent {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .codex: "Codex"
        case .copilot: "GitHub Copilot"
        case .cursor: "Cursor"
        case .geminiCLI: "Gemini CLI"
        case .vsCode: "VS Code"
        }
    }

    // MARK: - entries

    private static func entry(
        for install: SkillGroups.Install, found: [AIToolsSkillsFindings.Found],
        state: AIToolsSkillLocalState?, isDuplicate: Bool
    ) -> (Section, AIToolsSourceEntry) {
        // The real folder of a skill, where there is one, over a link to it.
        let place = install.places.first { !$0.isLink } ?? install.places[0]
        let global = found.filter { $0.project == nil }.map(\.skill)
        let agents = Set((global.isEmpty ? install.places : global).compactMap(\.agent))
            .map(name).sorted().joined(separator: ", ")
        let isShared = global.contains { $0.agent == nil }
        let projects = Set(found.compactMap(\.project)).sorted().joined(separator: ", ")
        let origin = origin(of: install.places)
        var plugin: AIToolsPluginIdentity?
        if case .plugin(let identity) = origin { plugin = identity }

        let access: String
        if isShared {
            access = tr("Leży w folderze wspólnym, który czytają też Codex, Gemini CLI i Cursor. Zmiana w nim dotyczy każdego agenta, który go używa.")
        } else if global.isEmpty, install.isInSharedFolder {
            access = trf("Leży w folderze wspólnym projektu %@. Zmiana dotyczy każdego agenta, który go tam czyta.", projects)
        } else if global.isEmpty {
            access = trf("Należy do projektu %@. Używa go: %@.", projects, agents)
        } else if Set(global.compactMap(\.agent)).count > 1 {
            access = trf("Używają go: %@. To jeden folder, więc zmiana dotyczy każdego z nich.", agents)
        } else {
            access = trf("Używa go: %@.", agents)
        }

        let sentences = [
            access,
            words(for: origin),
            state.map { words(for: $0, of: origin) } ?? tr("Nie zdążyłam sprawdzić, czy się zmienił."),
            isDuplicate ? tr("Pod tą samą nazwą jest jeszcze inny folder, więc to możliwy duplikat. Niczego nie łączę.") : nil,
        ]
        let detail = [
            agents.isEmpty ? nil : agents,
            install.isInSharedFolder ? tr("folder wspólny") : nil,
            projects.isEmpty ? nil : trf("projekt %@", projects),
            isDuplicate ? tr("możliwy duplikat") : nil,
        ]

        let entry = AIToolsSourceEntry(
            id: id(of: install.folder),
            name: place.name,
            detail: detail.compactMap { $0 }.joined(separator: " · "),
            badge: badge(state),
            explanation: sentences.compactMap { $0 }.joined(separator: " "),
            rows: rows(state),
            // The action names no client, and only the plugins of Claude Code have a list to show.
            action: place.agent == .codex ? nil : plugin.map { .showPlugin($0) },
            // A plugin's skill follows its plugin, and no rule names a project's skill yet.
            item: plugin != nil || global.isEmpty ? nil : .skill(name: place.name, agent: isShared ? nil : place.agent)
        )
        let section: Section = plugin != nil ? .plugin : global.isEmpty ? .project : isShared ? .shared : .own
        return (section, entry)
    }

    private static func managedEntry(for skill: AIToolsSkill) -> AIToolsSourceEntry {
        let agent = skill.agent.map(name)
        return AIToolsSourceEntry(
            id: id(of: skill.folder),
            name: skill.name,
            detail: agent,
            badge: AIToolsSourceBadge(text: tr("Od programu"), variant: .neutral),
            explanation: trf("Przynosi go i sam podmienia program %@, więc nic przy nim nie robię.", owner(skill.agent))
        )
    }

    private static func linkEntry(_ link: AIToolsSkillsFindings.Link) -> AIToolsSourceEntry {
        AIToolsSourceEntry(
            id: "link:\(link.project.map(id) ?? ""):\(link.agent?.rawValue ?? "shared"):\(link.name)",
            name: link.name,
            detail: [owner(link.agent), link.project.map { trf("projekt %@", $0) }]
                .compactMap { $0 }.joined(separator: " · "),
            badge: AIToolsSourceBadge(text: tr("Nie działa"), variant: .attention),
            explanation: words(for: link.reason)
        )
    }

    private static func badge(_ state: AIToolsSkillLocalState?) -> AIToolsSourceBadge {
        switch state {
        case .unchanged: AIToolsSourceBadge(text: tr("Bez zmian"), variant: .success)
        case .changed: AIToolsSourceBadge(text: tr("Zmieniony"), variant: .attention)
        case .noBasis(.managedByPlugin): AIToolsSourceBadge(text: tr("Z pluginu"), variant: .neutral)
        case .noBasis: AIToolsSourceBadge(text: tr("Nie wiem"), variant: .neutral)
        case nil: AIToolsSourceBadge(text: tr("Niesprawdzony"), variant: .neutral)
        }
    }

    private static func rows(_ state: AIToolsSkillLocalState?) -> [AIToolsDetailsRow] {
        guard case .changed(let changes) = state else { return [] }
        var rows = changes.prefix(shownFileLimit).map { change in
            let label = switch change.kind {
            case .added: tr("Dodany plik")
            case .removed: tr("Usunięty plik")
            case .changed: tr("Zmieniony plik")
            }
            return AIToolsDetailsRow(label: label, value: change.path)
        }
        if changes.count > shownFileLimit {
            rows.append(AIToolsDetailsRow(label: tr("I jeszcze"), value: trp("%@ plików", changes.count - shownFileLimit)))
        }
        return rows
    }

    // MARK: - the page

    private static func summary(skillCount: Int, findings: AIToolsSkillsFindings, duplicated: Int) -> String {
        let changed = findings.states.values.filter { if case .changed = $0 { true } else { false } }.count
        return [
            trp("%@ skilli", skillCount),
            changed > 0 ? trf("ze zmianami: %@", "\(changed)") : nil,
            duplicated > 0 ? trf("możliwe duplikaty: %@", "\(duplicated)") : nil,
            findings.links.isEmpty ? nil : trf("niedziałające dowiązania: %@", "\(findings.links.count)"),
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    private static func notes(_ findings: AIToolsSkillsFindings) -> [String] {
        var notes: [String] = []
        if findings.isInterrupted {
            notes.append(tr("Czytanie zostało przerwane, więc ta lista może być niepełna."))
        }
        notes += findings.problems.map { problem in
            let place = name(of: problem.place)
            let named = problem.project.map { trf("%@ w projekcie %@", place, $0) } ?? place
            return "\(named): \(words(for: problem.reason))"
        }
        if findings.areCodexPluginsUnreadable {
            notes.append(tr("Nie umiem odczytać pluginów Codex, więc ich skilli tu nie ma."))
        }
        if findings.unreadableCodexCount > 0 {
            notes.append(trf("Pozycje Codex, których nie udało mi się odczytać: %@", "\(findings.unreadableCodexCount)"))
        }
        notes.append(tr("Pokazuję skille Claude Code, Codex i z folderu wspólnego. Własnych folderów Gemini CLI i Cursor jeszcze nie czytam."))
        notes.append(tr("Aktualizowania skilli jeszcze nie obsługuję, więc żadnej aktualizacji tu nie proponuję."))
        var seen: Set<String> = []
        return notes.filter { seen.insert($0).inserted }
    }

    private static func precedes(_ first: AIToolsSourceEntry, _ second: AIToolsSourceEntry) -> Bool {
        let byName = first.name.localizedStandardCompare(second.name)
        return byName == .orderedSame ? first.id < second.id : byName == .orderedAscending
    }

    /// Stable between reads, and it tells nothing of the path.
    private static func id(of text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
