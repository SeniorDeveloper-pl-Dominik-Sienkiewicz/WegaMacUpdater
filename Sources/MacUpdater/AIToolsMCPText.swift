import Foundation
import MacUpdaterCore

/// What the page of MCP servers says. Of an address it shows the host only, and of a program its
/// name only.
enum AIToolsMCPText {
    static func page(_ clients: [AIToolsMCPClientServers], areCodexPluginsRead: Bool) -> AIToolsSourcePage {
        let count = clients.reduce(0) { $0 + $1.servers.count }
        var problems = clients.flatMap { client in client.files.compactMap { problem($0, of: client.client) } }
        if !areCodexPluginsRead {
            problems.append(tr("Codex: nie umiem odczytać listy pluginów, więc nie pokazuję serwerów, które z nich pochodzą."))
        }
        let isEmpty = count == 0 && problems.isEmpty
        let packages = MCPPackageDependents.groups(of: clients.flatMap(\.servers).map { ($0.server, $0.link) })
        return AIToolsSourcePage(
            summary: count == 0 && !problems.isEmpty ? tr("Nie wiem, ile masz serwerów MCP") : trp("%@ serwerów", count),
            notes: unique(problems) + [
                isEmpty ? tr("Nie znalazłam serwerów MCP w ustawieniach Claude Code, Codex ani Gemini CLI.") : nil,
                tr("Serwerów ustawionych w pojedynczych projektach nie czytam. Nie sprawdzam też, które serwery są wyłączone."),
            ].compactMap(\.self),
            groups: clients.filter { !$0.servers.isEmpty }.map { group($0, packages) }
        )
    }

    static func name(of client: AIToolsAgent) -> String {
        switch client {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .codex: "Codex"
        case .copilot: "GitHub Copilot"
        case .cursor: "Cursor"
        case .geminiCLI: "Gemini CLI"
        case .vsCode: "VS Code"
        }
    }

    /// The servers that share a package, told apart by the client.
    static func names(_ servers: [MCPPackageDependents.Server]) -> String {
        servers.map { "\($0.name) (\(name(of: $0.client)))" }.joined(separator: ", ")
    }

    private static func group(_ client: AIToolsMCPClientServers, _ packages: [MCPPackageDependents]) -> AIToolsSourceGroup {
        var seen: [String: Int] = [:]
        let entries = client.servers.map { found in
            // Two files of one plugin or administrator can name the same server.
            let key = found.server.item.key
            seen[key, default: 0] += 1
            let place = seen[key, default: 1]
            return entry(found, id: place == 1 ? key : "\(key)#\(place)", packages)
        }
        return AIToolsSourceGroup(id: client.client.rawValue, title: name(of: client.client), entries: entries)
    }

    private static func entry(
        _ found: AIToolsMCPClientServers.Server, id: String, _ packages: [MCPPackageDependents]
    ) -> AIToolsSourceEntry {
        let kind = AIToolsMCPServerKind(found.server)
        let dependents = packages.first { found.link == .package($0.package) }?.servers ?? []
        let version: String? = if case .temporaryPackage(_, let version) = kind.install { version } else { nil }
        return AIToolsSourceEntry(
            id: id,
            name: found.server.name,
            detail: launchWords(kind),
            version: version,
            explanation: explanation(found, kind, dependents),
            rows: rows(found, kind),
            action: action(found, kind)
        )
    }

    private static func action(_ found: AIToolsMCPClientServers.Server, _ kind: AIToolsMCPServerKind) -> AIToolsSourceAction? {
        // The action names no client, and only Claude Code's plugins have a list of their own to show.
        if case .plugin(let plugin) = kind.install { return found.server.client == .claudeCode ? .showPlugin(plugin) : nil }
        guard case .package(let package) = found.link else { return nil }
        if case .uvTool(let name) = package { return .change(.update(.uvTool(name: name))) }
        return package.updateKey.map(AIToolsSourceAction.showUpdate)
    }

    private static func unique(_ texts: [String]) -> [String] {
        texts.reduce(into: []) { kept, text in
            if !kept.contains(text) { kept.append(text) }
        }
    }
}

// MARK: - One server

private extension AIToolsMCPText {
    static func launchWords(_ kind: AIToolsMCPServerKind) -> String {
        switch kind.install {
        case .plugin: tr("Pochodzi z pluginu")
        case .remoteService: tr("Działa poza tym Makiem")
        case .temporaryPackage: tr("Pakiet pobierany przy starcie")
        case .ownScript: tr("Skrypt na tym Macu")
        case .localProgram: tr("Program zainstalowany na tym Macu")
        case .notEstablished: tr("Nie wiem, co uruchamia")
        }
    }

    static func explanation(
        _ found: AIToolsMCPClientServers.Server, _ kind: AIToolsMCPServerKind, _ dependents: [MCPPackageDependents.Server]
    ) -> String {
        switch kind.install {
        case .plugin(let plugin):
            return trf("Ten serwer należy do pluginu %@. Zmienia się razem z nim, więc nie aktualizuję go osobno.", plugin.name)
        case .remoteService:
            return tr("Ten serwer działa pod adresem w sieci. Aktualizuje go ten, kto go prowadzi, więc nie mam tu czego aktualizować.")
        case .temporaryPackage(let name, let version?):
            return trf("Ustawienia proszą o pakiet %@ dokładnie w wersji %@. Nie zmieniam ustawień, więc nie zaktualizuję tego serwera.", name, version)
        case .temporaryPackage(let name, nil):
            return trf("Ustawienia nie podają dokładnej wersji pakietu %@. Jest ona wybierana przy starcie serwera, więc nie wiem, która działa, i nie aktualizuję jej.", name)
        case .ownScript:
            return tr("Ten serwer to skrypt. Nie wiem, skąd pochodzi, więc go nie aktualizuję.")
        case .localProgram:
            return programExplanation(found.link ?? .none(.placeNotEstablished), dependents)
        case .notEstablished:
            return tr("Z ustawień nie wynika, co naprawdę uruchamia ten serwer, więc nie mogę go aktualizować.")
        }
    }

    static func programExplanation(_ link: AIToolsMCPPackageLink, _ dependents: [MCPPackageDependents.Server]) -> String {
        switch link {
        case .package(.uvTool(let name)):
            trf("Ten serwer uruchamia program z narzędzia %@, zainstalowanego przez uv. Jego aktualizacja obejmie wszystkie serwery, które z niego korzystają: %@.", name, names(dependents))
        case .package(let package) where dependents.count > 1:
            trf("Ten serwer uruchamia program z pakietu %@ (%@). Korzystają z niego: %@. To jeden pakiet i jedna aktualizacja, a nowszą wersję pokażę w „Aktualizacjach”, jeśli ją znajdę.", package.name, installer(of: package), names(dependents))
        case .package(let package):
            trf("Ten serwer uruchamia program z pakietu %@ (%@). Ten pakiet sprawdzam w „Aktualizacjach” i tam pokażę nowszą wersję, jeśli ją znajdę.", package.name, installer(of: package))
        case .none(.placeNotEstablished):
            tr("Nie wiem, którą kopię programu uruchamia ten serwer, więc nie wiem, z jakiego pakietu pochodzi, i go nie aktualizuję.")
        case .none(.programMissing):
            tr("Nie znalazłam programu, który ma uruchamiać ten serwer, więc nie mam czego aktualizować.")
        case .none(.packageNotConfirmed):
            tr("Program tego serwera leży wśród pakietów, ale nie potwierdziłam, z którego pochodzi. Dlatego go nie aktualizuję.")
        case .none(.anotherNpm):
            tr("Program tego serwera zainstalował npm, ale nie potwierdziłam, że to ten npm, którym aktualizuję pakiety. Dlatego go nie aktualizuję.")
        case .none(.versionManager):
            tr("Program tego serwera należy do narzędzia, które samo wybiera wersje. Dlatego go nie aktualizuję.")
        case .none(.partOfAnApp):
            tr("Program tego serwera jest częścią aplikacji i zmienia się razem z nią, więc nie aktualizuję go osobno.")
        case .none(.unknownInstaller):
            tr("Nie wiem, kto zainstalował program tego serwera, więc go nie aktualizuję.")
        }
    }

    static func rows(_ found: AIToolsMCPClientServers.Server, _ kind: AIToolsMCPServerKind) -> [AIToolsDetailsRow] {
        var program: String?
        var host: String?
        switch found.server.launch {
        case .command(let name, _): program = name
        case .remote(let name): host = name ?? tr("Nie ustalono")
        case nil: break
        }
        var package: String?
        if case .temporaryPackage(let name, _) = kind.install { package = name }
        if case .package(let linked) = found.link { package = "\(linked.name) (\(installer(of: linked)))" }
        return [
            (tr("Program"), program),
            (tr("Pakiet"), package),
            (tr("Adres"), host),
            (tr("Zakres"), scope(found.server.scope)),
        ]
        .compactMap { label, value in value.map { AIToolsDetailsRow(label: label, value: $0) } }
    }

    static func installer(of package: AIToolsMCPPackage) -> String {
        switch package {
        case .npm: "npm"
        case .homebrewFormula, .homebrewCask: "Homebrew"
        case .uvTool: "uv"
        }
    }

    static func scope(_ scope: AIToolsScope) -> String? {
        switch scope {
        case .user: tr("Dla Ciebie, we wszystkich projektach")
        case .managed: tr("Ustawiony przez administratora")
        case .project, .local, .other: nil
        }
    }
}

// MARK: - Files

private extension AIToolsMCPText {
    /// `nil` for a file that was read, or that is not there.
    static func problem(_ file: MCPConfigFile, of client: AIToolsAgent) -> String? {
        let place = placeWords(file.place, of: client)
        switch file.state {
        case .read, .missing:
            return nil
        case .incomplete where file.place == .extensions:
            return trf("%@: te rozszerzenia też mogą dodawać serwery. Nie umiem ich jeszcze pokazać.", place)
        case .incomplete:
            return trf("%@: nie wszystko umiem odczytać, więc serwerów może być więcej.", place)
        case .damaged:
            return trf("%@: nie umiem odczytać serwerów. Plik jest uszkodzony albo ma format, którego nie znam. Niczego w nim nie zmieniłam.", place)
        case .noPermission:
            return trf("%@: macOS nie pozwala mi odczytać serwerów.", place)
        case .outside:
            return trf("%@: ustawienia leżą poza folderem tego programu, więc ich nie otwieram.", place)
        }
    }

    static func placeWords(_ place: MCPConfigPlace, of client: AIToolsAgent) -> String {
        let client = name(of: client)
        return switch place {
        case .user, .local, .project: client
        case .managed, .managedDefaults: trf("%@, ustawienia administratora", client)
        case .pluginList: trf("%@, lista pluginów", client)
        case .pluginServers(let plugin), .pluginManifest(let plugin): trf("%@, plugin %@", client, plugin.name)
        case .extensions: trf("%@, rozszerzenia", client)
        }
    }
}
