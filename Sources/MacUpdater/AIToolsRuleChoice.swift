import MacUpdaterCore

/// One rule the menu of an AI item can write.
enum AIToolsRuleChoice: Hashable {
    case ignore
    case skip(String)
    /// `exact` holds that one identifier; otherwise it is the highest version still offered.
    case pin(String, exact: Bool)

    static func available(
        for item: AIToolsItem, installed: AIToolsInstalledFacts, offered: AIToolsFact?
    ) -> [AIToolsRuleChoice] {
        var choices: [AIToolsRuleChoice] = [.ignore]
        let held = installed.version ?? installed.revision
        // Skipping what is installed would leave the rule broken at once.
        if let offered {
            switch offered {
            case .version(let version):
                if version != installed.version { choices.append(.skip(version)) }
            case .revision(let revision):
                if !(installed.revision.map { AIToolsRevision.same($0, revision) } ?? false) {
                    choices.append(.skip(revision))
                }
            }
        }
        guard let held else { return choices }
        if !AIToolsRuleText.hasNoOrder(held, of: item) { choices.append(.pin(held, exact: false)) }
        choices.append(.pin(held, exact: true))
        return choices
    }

    var title: String {
        switch self {
        case .ignore: tr("Nie aktualizuj")
        case .skip: tr("Pomiń tę wersję")
        case .pin(let version, true): trf("Przypnij: dokładnie %@", AIToolsRuleText.short(version))
        case .pin(let version, false): trf("Przypnij: nie nowsze niż %@", version)
        }
    }

    func entry(for item: AIToolsItem) -> UpdatePolicyEntry {
        let name = AIToolsRuleText.name(of: item)
        switch self {
        case .ignore:
            return .init(key: item.key, displayName: name, policy: .ignored)
        case .skip(let version):
            return .init(key: item.key, displayName: name, policy: .skipped(version: version))
        case .pin(let version, let exact):
            return .init(key: item.key, displayName: name, policy: .pinned(version: version),
                         holdsExactVersion: exact ? true : nil)
        }
    }

    func message(for item: AIToolsItem) -> String {
        let name = AIToolsRuleText.name(of: item)
        switch self {
        case .ignore:
            return trf("Nie będę proponować aktualizacji %@.", name)
        case .skip(let version):
            return trf("Pominęłam %@ dla %@. Inne wydania pokażę.", AIToolsRuleText.short(version), name)
        case .pin(let version, true):
            return trf("Przypięłam %@: dokładnie %@.", name, AIToolsRuleText.short(version))
        case .pin(let version, false):
            return trf("Przypięłam %@: nie nowsze niż %@.", name, version)
        }
    }
}
