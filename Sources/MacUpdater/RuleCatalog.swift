import Foundation
import MacUpdaterCore

struct RuleSubject: Equatable {
    let key: String
    let alias: String?
    let name: String
    let installed: String?
    let offered: String?

    var keys: Set<String> { Set([key, alias].compactMap { $0 }) }

    init(_ update: InspectedUpdate) {
        switch update {
        case .outdated(let item, _):
            key = item.policyKey
            alias = nil
            name = item.name
            installed = item.from
            offered = item.to
        case .manual(let app):
            key = app.policyKey
            alias = app.caskPolicyToken.map { UpdatePlanner.key(name: $0, kind: .cask) }
            name = app.name
            installed = app.installedVersion
            offered = app.availableVersion
        }
    }

    static func source(_ key: String) -> String {
        if key.hasPrefix("c:") { return "Homebrew · cask" }
        if key.hasPrefix("f:") { return tr("Narzędzia Homebrew") }
        if key.hasPrefix("a:") { return "Mac App Store" }
        if key.hasPrefix("n:") { return "npm" }
        if key.hasPrefix("ai:") { return AIToolsRuleText.source(key) }
        if key.hasPrefix("manual:"), let path = key.split(separator: "|", maxSplits: 1).last, key.contains("|") {
            return tr("U producenta") + " · " + (String(path) as NSString).abbreviatingWithTildeInPath
        }
        return tr("Nieznane źródło")
    }
}

struct RuleCatalog {
    let packages: [OutdatedItem]
    let manual: [ManualOutdatedApp]

    func current(_ key: String) -> RuleSubject? {
        if let item = packages.first(where: { $0.policyKey == key }) {
            return RuleSubject(.outdated(item, iconPath: nil))
        }
        return manual.first(where: { $0.policyKey == key }).map { RuleSubject(.manual($0)) }
    }

    func affected(by entry: UpdatePolicyEntry) -> [String] {
        let policies = [entry.key: entry.policy]
        let names = packages.filter {
            UpdatePlanner.isSuppressed(key: $0.policyKey, availableVersion: $0.to, policies: policies)
        }.map(\.name)
        let apps = manual.filter { app in
            RuleSubject(.manual(app)).keys.contains(entry.key)
                && UpdatePlanner.isSuppressed(key: entry.key, availableVersion: app.availableVersion, policies: policies)
        }.map(\.name)
        return (names + apps).sorted()
    }
}
