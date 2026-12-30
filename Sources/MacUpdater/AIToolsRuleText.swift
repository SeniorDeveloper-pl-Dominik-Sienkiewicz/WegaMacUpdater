import MacUpdaterCore

/// What Wega says about the saved rules of AI items.
enum AIToolsRuleText {
    static var automaticUpdatesNote: String {
        tr("Reguła działa tylko w Wedze. Nie wyłącza własnych automatycznych aktualizacji programu, który z tego korzysta.")
    }

    /// The kind and owner an `ai:` key names. It never carries the profile of an editor.
    static func source(_ key: String) -> String {
        guard let item = AIToolsItem(key: key) else { return tr("Narzędzia AI") }
        switch item {
        case .plugin(_, let agent): return trf("Plugin · %@", productName(agent))
        case .skill(_, let agent): return trf("Skill · %@", agent.map(productName) ?? tr("wspólny folder"))
        case .agentCLI(let agent): return trf("Polecenie · %@", productName(agent))
        case .mcpServer(_, let agent, _, _): return trf("Serwer MCP · %@", productName(agent))
        case .editorExtension(_, let editor, _): return trf("Rozszerzenie · %@", productName(editor))
        case .model: return trf("Model · %@", "Ollama")
        case .uvTool: return trf("Program · %@", "uv")
        case .geminiExtension: return trf("Rozszerzenie · %@", productName(.geminiCLI))
        }
    }

    static func name(of item: AIToolsItem) -> String {
        switch item {
        case .plugin(let identity, _): identity.name
        case .skill(let name, _), .mcpServer(let name, _, _, _), .model(let name), .uvTool(let name),
             .geminiExtension(let name): name
        case .agentCLI(let agent): productName(agent)
        case .editorExtension(let id, _, _): id
        }
    }

    /// The entry as a list shows it: the name read from an AI key, otherwise the one saved with it.
    /// It is for words only; the store still holds, and removes, the saved entry.
    static func listed(_ entry: UpdatePolicyEntry) -> UpdatePolicyEntry {
        var listed = entry
        listed.displayName = AIToolsItem(key: entry.key).map(name) ?? entry.displayName
        return listed
    }

    static func description(of entry: UpdatePolicyEntry) -> String {
        let isAI = entry.key.hasPrefix("ai:")
        switch entry.policy {
        case .ignored:
            return tr("Wszystkie wydania do usunięcia reguły")
        case .skipped(let version):
            return trf("Pomija tylko %@. Inne wydania są widoczne.", isAI ? short(version) : version)
        case .pinned(let version):
            // `AIToolsItemRules` holds exactly what has no order, whether or not the rule says so.
            if isAI, entry.holdsExactVersion == true || hasNoOrder(version, of: AIToolsItem(key: entry.key)) {
                return trf("Trzyma dokładnie %@. Inne wydania ukrywa do usunięcia reguły.", short(version))
            }
            return trf("Ukrywa wersje nowsze niż %@ do usunięcia reguły", version)
        }
    }

    static func standing(_ standing: AIToolsRuleStanding) -> String? {
        switch standing {
        case .kept:
            nil
        case .notEstablished:
            tr("Nie umiem sprawdzić, czy ta reguła się trzyma.")
        case .broken(let installed):
            switch installed {
            case .version(let text), .revision(let text):
                trf("Mimo Twojej reguły masz teraz %@. Zmieniło się to poza Wegą.", short(text))
            }
        }
    }

    /// A revision or a digest: nothing says whether another one is newer.
    static func hasNoOrder(_ identifier: String, of item: AIToolsItem?) -> Bool {
        if case .model = item { return true }
        if case .revision = AIToolsFact.reading(identifier) { return true }
        return digest(identifier) != nil
    }

    /// A revision or a digest shortened to its first 12 characters; a version as it is.
    static func short(_ identifier: String) -> String {
        if let digest = digest(identifier) { return String(digest.prefix(12)) }
        if case .revision(let revision) = AIToolsFact.reading(identifier) { return String(revision.prefix(12)) }
        return identifier
    }

    private static func digest(_ identifier: String) -> Substring? {
        let marker = "sha256:"
        if identifier.hasPrefix(marker) { return identifier.dropFirst(marker.count) }
        return identifier.count == 64 && identifier.allSatisfy(\.isHexDigit) ? identifier[...] : nil
    }

    private static func productName(_ agent: AIToolsAgent) -> String {
        switch agent {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .codex: "Codex"
        case .copilot: "Copilot"
        case .cursor: "Cursor"
        case .geminiCLI: "Gemini CLI"
        case .vsCode: "VS Code"
        }
    }
}
