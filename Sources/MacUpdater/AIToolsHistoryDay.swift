import Foundation
import MacUpdaterCore

enum AIToolsHistoryFilter: CaseIterable { case all, aiTools }

/// One day of the history with the updates of apps and the operations on AI tools in one order.
struct AIToolsHistoryDay: Identifiable {
    enum Entry: Identifiable {
        case app(UpdateHistoryTimeline.Event)
        case aiTools(AIToolsOperationHistoryEntry)

        enum EntryID: Hashable { case app(Int), aiTools(UUID) }

        var id: EntryID {
            switch self {
            case .app(let event): .app(event.id)
            case .aiTools(let entry): .aiTools(entry.id)
            }
        }

        var date: Date {
            switch self {
            case .app(let event): event.date
            case .aiTools(let entry): entry.record.finishedAt ?? entry.record.startedAt
            }
        }
    }

    let date: Date
    let entries: [Entry]
    var id: Date { date }

    /// Newest first. `aiTools` comes oldest first, as the journal gives it.
    static func days(
        apps: [UpdateHistoryTimeline.Day], aiTools: [AIToolsOperationHistoryEntry],
        filter: AIToolsHistoryFilter, calendar: Calendar
    ) -> [Self] {
        let updates = filter == .all ? apps.flatMap(\.events).map(Entry.app) : []
        let ordered = (updates + aiTools.reversed().map(Entry.aiTools)).enumerated()
            .sorted { ($1.element.date, $0.offset) < ($0.element.date, $1.offset) }
            .map(\.element)
        return Dictionary(grouping: ordered) { calendar.startOfDay(for: $0.date) }
            .map { Self(date: $0.key, entries: $0.value) }
            .sorted { $0.date > $1.date }
    }
}
