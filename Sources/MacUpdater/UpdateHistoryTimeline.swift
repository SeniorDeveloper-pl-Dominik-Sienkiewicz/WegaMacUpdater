import Foundation
import MacUpdaterCore

enum UpdateHistoryTimeline {
    enum Action: Equatable {
        case undo(UndoableUpdate), copies, unavailable
    }

    enum Restoration { case manual, automatic, failed }

    struct Day: Identifiable {
        let date: Date
        let events: [Event]
        var id: Date { date }
    }

    struct Event: Identifiable {
        let id: Int
        let date: Date
        let trigger: UpdateJournalEntry.Trigger
        let items: [UpdateJournalItem]
        let restoration: Restoration?
        var ambiguousTokens = Set<String>()

        func action(for item: UpdateJournalItem, copies: [UndoableUpdate], now: Date) -> Action {
            let proposed = UpdateHistoryTimeline.action(for: item, copies: copies, now: now)
            if case .undo = proposed, ambiguousTokens.contains(item.name) { return .copies }
            return proposed
        }
    }

    private struct Link: Hashable {
        let operation: UUID
        let token: String
    }

    static func days(runs: [UpdateJournalEntry], operations: [UpdateOperation], calendar: Calendar) -> [Day] {
        var events: [Event] = []
        var represented = Set<Link>()
        let links = runs.flatMap(\.items).compactMap { item in
            item.operationID.map { Link(operation: $0, token: item.name) }
        }
        let duplicates = Dictionary(grouping: links, by: { $0 }).filter { $0.value.count > 1 }
        for run in runs {
            let ambiguous = run.items.compactMap { item -> String? in
                guard let id = item.operationID, duplicates[Link(operation: id, token: item.name)] != nil else { return nil }
                return item.name
            }
            events.append(Event(id: events.count, date: run.finishedAt, trigger: run.trigger,
                                items: run.items, restoration: nil, ambiguousTokens: Set(ambiguous)))
            for item in run.items {
                if let failure = item.restoreFailedAt {
                    events.append(Event(id: events.count, date: failure, trigger: .manual, items: [item], restoration: .failed))
                }
                if let restored = item.restoredAt {
                    events.append(Event(id: events.count, date: restored, trigger: .manual, items: [item], restoration: .manual))
                }
                if let operation = item.operationID, item.restoredAt != nil || item.phase == .rolledBack || item.phase == .publisherChangedAndRolledBack {
                    represented.insert(Link(operation: operation, token: item.name))
                }
            }
        }
        for operation in operations {
            for item in operation.items where item.phase == .rolledBack {
                let key = Link(operation: operation.id, token: item.token)
                guard represented.insert(key).inserted,
                      let time = item.history.last(where: { $0.phase == .rolledBack })?.at else { continue }
                let restored = UpdateJournalItem(name: item.token, kind: "cask", phase: .rolledBack,
                                                 upgraded: false, rolledBack: true, publisherChanged: false,
                                                 previousVersion: item.preUpgradeVersion, operationID: operation.id)
                events.append(Event(id: events.count, date: time,
                                    trigger: operation.trigger == .background && !item.rolledBackByUser ? .background : .manual,
                                    items: [restored], restoration: item.rolledBackByUser ? .manual : .automatic))
            }
        }
        let sorted = events.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
        let groups = Dictionary(grouping: sorted) { calendar.startOfDay(for: $0.date) }
        return groups.map { Day(date: $0.key, events: $0.value) }.sorted { $0.date > $1.date }
    }

    static func action(for item: UpdateJournalItem, copies: [UndoableUpdate], now: Date) -> Action {
        guard item.kind == "cask", item.restoredAt == nil, !item.rolledBack else { return .unavailable }
        let matches = copies.filter { $0.token == item.name }
        guard let latest = matches.max(by: { $0.updatedAt < $1.updatedAt }), latest.expiresAt >= now else { return .unavailable }
        guard latest.operationID == item.operationID, matches.filter({ $0.updatedAt == latest.updatedAt }).count == 1
        else { return .copies }
        return .undo(latest)
    }
}
