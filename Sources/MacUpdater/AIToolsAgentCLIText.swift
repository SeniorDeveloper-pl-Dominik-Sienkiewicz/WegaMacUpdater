import Foundation
import MacUpdaterCore

/// What the page of the agent commands says. It shows no path: a copy is told apart by its owner.
enum AIToolsAgentCLIText {
    static func page(
        _ scan: AgentCLIScan, changes: [AgentCLIActiveChange], checkedNpmPrefix: String?,
        vendorPage: (AIToolsAgent) -> URL?
    ) -> AIToolsSourcePage {
        let found = AIToolsAgent.allCases.compactMap { agent -> (AIToolsAgent, [AgentCLIInstall])? in
            let installs = scan.installs.filter { $0.agent == agent }
            return installs.isEmpty ? nil : (agent, installs)
        }
        return AIToolsSourcePage(
            summary: scan.installs.isEmpty
                ? tr("Nie znalazłam komend agentów.")
                : trp("%@ kopii", scan.installs.count),
            notes: notes(scan, found: found, changes: changes),
            groups: found.map { agent, installs in
                let isUnknown = scan.agentsWithUnknownActive.contains(agent)
                return AIToolsSourceGroup(
                    id: agent.rawValue, title: name(of: agent),
                    entries: installs.enumerated().map { index, install in
                        entry(
                            install, id: "\(agent.rawValue):\(index)", isActiveUnknown: isUnknown,
                            link: AgentCLIPackageLink.link(for: install, checkedNpmPrefix: checkedNpmPrefix),
                            vendorPage: vendorPage
                        )
                    }
                )
            }
        )
    }

    private static func notes(
        _ scan: AgentCLIScan, found: [(AIToolsAgent, [AgentCLIInstall])], changes: [AgentCLIActiveChange]
    ) -> [String] {
        // Without a single copy there is no agent to name.
        if found.isEmpty {
            return scan.agentsWithUnknownActive.isEmpty
                ? []
                : [tr("Nie udało mi się sprawdzić, co uruchamia Terminal, więc szukałam tylko w zwykłych miejscach.")]
        }
        let changed = changes.map { change in
            change.current == nil
                ? trf("%@: od poprzedniego sprawdzenia Terminal nie znajduje już tej komendy.",
                      name(of: change.previous.agent))
                : trf("%@: od poprzedniego sprawdzenia w Terminalu działa inna kopia.",
                      name(of: change.previous.agent))
        }
        return changed + found.flatMap { agent, installs in
            [
                installs.count > 1
                    ? trf("%@: na tym Macu są %@.", name(of: agent), trp("%@ kopii", installs.count))
                    : nil,
                scan.agentsWithUnknownActive.contains(agent)
                    ? trf("%@: nie udało mi się ustalić, która kopia działa w Terminalu.", name(of: agent))
                    : nil,
            ].compactMap { $0 }
        }
    }

    private static func entry(
        _ install: AgentCLIInstall, id: String, isActiveUnknown: Bool, link: AgentCLIPackageLink,
        vendorPage: (AIToolsAgent) -> URL?
    ) -> AIToolsSourceEntry {
        let action: AIToolsSourceAction? = switch link {
        case let .linked(key): .showUpdate(key: key)
        case .notLinked(.vendorInstaller): vendorPage(install.agent).map(AIToolsSourceAction.openPage)
        case .notLinked: nil
        }
        let state: String? = if install.isActive {
            tr("To tę kopię uruchamia Terminal.")
        } else if isActiveUnknown {
            nil
        } else {
            tr("Terminal jej nie uruchamia.")
        }
        return AIToolsSourceEntry(
            id: id,
            name: name(of: install.agent),
            detail: owner(install.owner),
            badge: install.isActive ? AIToolsSourceBadge(text: tr("Ta działa"), variant: .info) : nil,
            version: install.version,
            explanation: [
                state,
                reason(link, agent: install.agent),
                install.version == nil ? tr("Nie udało mi się odczytać jej wersji.") : nil,
            ].compactMap { $0 }.joined(separator: " "),
            action: action
        )
    }

    /// Who updates the copy, or why Wega cannot tell or act.
    private static func reason(_ link: AgentCLIPackageLink, agent: AIToolsAgent) -> String {
        switch link {
        case .linked:
            tr("Tę kopię aktualizuję w „Aktualizacjach” i tam obowiązują jej reguły.")
        case .notLinked(.otherNpmPrefix):
            tr("Zainstalował ją inny npm niż ten, który sprawdzam, więc jej nie zaktualizuję.")
        case .notLinked(.npmPrefixUnknown):
            tr("Nie udało mi się ustalić, czy to mój npm ją zainstalował, więc jej nie zaktualizuję.")
        case .notLinked(.vendorInstaller):
            vendorInstallerReason(agent)
        case let .notLinked(.application(app)):
            trf("Aktualizuje ją aplikacja %@, nie ja.", app)
        case .notLinked(.unknownOwner(.projectFolder)):
            tr("Należy do projektu w Twoim folderze, więc jej nie zmieniam.")
        case .notLinked(.unknownOwner(.versionManager)):
            tr("Zarządza nią menedżer wersji, więc jej nie zmieniam.")
        case .notLinked(.unknownOwner(.packageNotConfirmed)):
            tr("Nie potwierdziłam, z której paczki pochodzi, więc jej nie zaktualizuję.")
        case .notLinked(.unknownOwner(.unknownLocation)):
            tr("Nie wiem, kto ją zainstalował, więc jej nie zaktualizuję.")
        }
    }

    /// Only as far as the vendor documents it; see the page the entry's button opens.
    private static func vendorInstallerReason(_ agent: AIToolsAgent) -> String {
        switch agent {
        case .claudeCode:
            tr("Według producenta taka instalacja domyślnie sama aktualizuje się w tle. Ja jej nie zmieniam.")
        case .codex:
            tr("Według producenta zaktualizuje ją ponowne uruchomienie jego instalatora. Ja go nie uruchamiam.")
        case .claudeDesktop, .copilot, .cursor, .geminiCLI, .vsCode:
            tr("Aktualizuje ją instalator producenta, nie ja.")
        }
    }

    private static func owner(_ owner: AgentCLIOwner) -> String {
        switch owner {
        case let .homebrewFormula(name): trf("formuła Homebrew %@", name)
        case let .homebrewCask(token): trf("cask Homebrew %@", token)
        case .npm: "npm"
        case .vendorInstaller: tr("instalator producenta")
        case let .application(app): trf("kopia w aplikacji %@", app)
        case .notEstablished: tr("nieustalone pochodzenie")
        }
    }

    /// Product names, the same in every language.
    private static func name(of agent: AIToolsAgent) -> String {
        switch agent {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude"
        case .codex: "Codex"
        case .copilot: "Copilot"
        case .cursor: "Cursor"
        case .geminiCLI: "Gemini CLI"
        case .vsCode: "VS Code"
        }
    }
}
