import Foundation

package struct UpdateReliability: Sendable {
    package struct Record: Sendable {
        package let source: String
        package let name: String?
        package private(set) var attempts = 0
        package private(set) var failures = 0
        package private(set) var unconfirmed = 0
        package private(set) var review = 0
        package private(set) var lastFailure: Date?

        fileprivate mutating func record(_ phase: UpdateJournalItem.Phase, at date: Date) {
            attempts += 1
            switch phase {
            case .succeeded: break
            case .unconfirmed: unconfirmed += 1
            case .blockedBeforeUpgrade, .publisherChanged: review += 1
            case .executionFailed, .stillOutdated, .rolledBack, .publisherChangedAndRolledBack, .rollbackFailed:
                failures += 1
                lastFailure = max(lastFailure ?? date, date)
            }
        }

        fileprivate static func ordered(_ lhs: Self, _ rhs: Self) -> Bool {
            if lhs.failures != rhs.failures { return lhs.failures > rhs.failures }
            if lhs.unconfirmed != rhs.unconfirmed { return lhs.unconfirmed > rhs.unconfirmed }
            if lhs.review != rhs.review { return lhs.review > rhs.review }
            return (lhs.source, lhs.name ?? "") < (rhs.source, rhs.name ?? "")
        }
    }

    private struct Key: Hashable {
        let kind: String
        let name: String
    }

    package let sources: [Record]
    package let apps: [Record]

    package init(runs: [UpdateJournalEntry]) {
        var sources = [String: Record]()
        var apps = [Key: Record]()
        for run in runs {
            for item in run.items {
                let kind = item.kind == "mas" ? "appStore" : item.kind
                let source = kind == "formula" || kind == "cask" ? "Homebrew" : kind
                let key = Key(kind: kind, name: item.name)
                sources[source, default: Record(source: source, name: nil)].record(item.phase, at: run.finishedAt)
                apps[key, default: Record(source: kind, name: item.name)].record(item.phase, at: run.finishedAt)
            }
        }
        self.sources = sources.values.sorted(by: Record.ordered)
        self.apps = apps.values.sorted(by: Record.ordered)
    }
}
