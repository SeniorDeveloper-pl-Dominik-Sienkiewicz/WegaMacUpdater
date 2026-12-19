import Foundation
import MacUpdaterCore

enum InspectorCardFacts {
    enum Backup: Equatable {
        case checking, planned, unavailable
    }

    struct NotesIdentity: Hashable {
        let key: String
        let path: URL?
        let version: String?
        let link: URL?
    }

    static func backup(token: String?, verdicts: [String: RollbackProtection.Verdict], resolved: Set<String>) -> Backup {
        guard let token else { return .unavailable }
        if case .protected = verdicts[token] { return .planned }
        if verdicts[token] != nil || resolved.contains(token) { return .unavailable }
        return .checking
    }

    static func notesIdentity(_ update: InspectedUpdate) -> NotesIdentity {
        switch update {
        case .outdated(let item, let path):
            return NotesIdentity(key: item.key, path: path, version: item.to, link: item.releaseNotes?.link)
        case .manual(let app):
            return NotesIdentity(key: app.policyKey, path: app.path, version: app.availableVersion, link: app.releaseNotes?.link)
        }
    }

    static func publisherLink(_ link: URL?) -> URL? {
        guard let link, link.scheme?.lowercased() == "https",
              let host = link.host, !host.isEmpty, link.user == nil, link.password == nil else { return nil }
        return link
    }

    static func applicableRules(_ update: InspectedUpdate, rules: [String: UpdatePolicy]) -> [UpdatePolicy] {
        switch update {
        case .outdated(let item, _):
            return [rules[item.policyKey]].compactMap { $0 }
        case .manual(let app):
            let alias = app.caskPolicyToken.map { "c:" + $0 }
            return [rules[app.policyKey], alias.flatMap { rules[$0] }].compactMap { $0 }
        }
    }
}
