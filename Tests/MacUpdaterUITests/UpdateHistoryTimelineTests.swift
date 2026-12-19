import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Local update history")
struct UpdateHistoryTimelineTests {
    private let midnight = Date(timeIntervalSince1970: 1_735_689_600)

    @Test func localDayBoundaryAndEqualTimestampsPreserveDistinctRuns() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 3600))
        let boundary = midnight.addingTimeInterval(-3600)
        let runs = [
            UpdateJournalEntry(finishedAt: boundary, trigger: .manual, items: []),
            UpdateJournalEntry(finishedAt: boundary.addingTimeInterval(-1), trigger: .background, items: []),
            UpdateJournalEntry(finishedAt: boundary, trigger: .external, items: [])
        ]
        let days = UpdateHistoryTimeline.days(runs: runs, operations: [], calendar: calendar)
        #expect(days.count == 2)
        let today = try #require(days.first)
        #expect(today.date == boundary)
        #expect(today.events.map(\.trigger) == [.external, .manual])
        #expect(Set(today.events.map(\.id)).count == 2)
        #expect(days.last?.events.map(\.trigger) == [.background])
    }

    private func item(_ operationID: UUID?, restored: Date? = nil, failed: Date? = nil) -> UpdateJournalItem {
        UpdateJournalItem(name: "demo", kind: "cask", phase: .succeeded, upgraded: true, rolledBack: false,
                          publisherChanged: false, previousVersion: "1", installedVersion: "2",
                          operationID: operationID, restoredAt: restored, restoreFailedAt: failed)
    }

    private func copy(id: UUID, offset: TimeInterval = 0) -> UndoableUpdate {
        UndoableUpdate(operationID: id, token: "demo", appPath: "/Demo.app", restoredVersion: "1",
                       updatedAt: midnight.addingTimeInterval(offset), expiresAt: midnight.addingTimeInterval(offset + 120))
    }

    @Test func onlyTheExactNewestSnapshotCanBeUsedDirectly() {
        let older = copy(id: UUID(), offset: -30)
        let newest = copy(id: UUID())
        let copies = [older, newest]
        let current = item(newest.operationID)
        #expect(UpdateHistoryTimeline.action(for: current, copies: copies, now: midnight) == .undo(newest))
        #expect(UpdateHistoryTimeline.action(for: item(older.operationID), copies: copies, now: midnight) == .copies)
        #expect(UpdateHistoryTimeline.action(for: item(nil), copies: copies, now: midnight) == .copies)
        #expect(UpdateHistoryTimeline.action(for: current, copies: [], now: midnight) == .unavailable)
        #expect(UpdateHistoryTimeline.action(for: current, copies: copies, now: newest.expiresAt) == .undo(newest))
        #expect(UpdateHistoryTimeline.action(for: current, copies: copies, now: newest.expiresAt.addingTimeInterval(1)) == .unavailable)
        #expect(UpdateHistoryTimeline.action(for: current, copies: [newest, copy(id: UUID())], now: midnight) == .copies)
        let restored = item(newest.operationID, restored: midnight)
        #expect(UpdateHistoryTimeline.action(for: restored, copies: copies, now: midnight) != .undo(newest))
    }

    @Test func duplicateLinksRequireTheCopiesList() throws {
        let copy = copy(id: UUID())
        let run = UpdateJournalEntry(finishedAt: midnight, trigger: .manual, items: [item(copy.operationID)])
        let days = UpdateHistoryTimeline.days(runs: [run, run], operations: [], calendar: .current)
        let events = try #require(days.first?.events)
        #expect(events.count == 2)
        for event in events {
            let item = try #require(event.items.first)
            #expect(event.action(for: item, copies: [copy], now: midnight) == .copies)
        }
    }

    @Test func manualUndoAndFailedAttemptAreDatedSeparatelyWithoutRepeatingTheOperation() throws {
        let operationID = UUID()
        let run = UpdateJournalEntry(finishedAt: midnight, trigger: .background, items: [
            item(operationID, restored: midnight.addingTimeInterval(120), failed: midnight.addingTimeInterval(60))
        ])
        let restored = UpdateOperationItem(token: "demo", appPath: "/Demo.app", bundleIdentifier: nil,
                                           preUpgradeVersion: "1", phase: .rolledBack,
                                           history: [.init(phase: .rolledBack, at: midnight.addingTimeInterval(120))])
        let operation = UpdateOperation(id: operationID, startedAt: midnight, trigger: .background, items: [restored])
        let events = UpdateHistoryTimeline.days(runs: [run], operations: [operation], calendar: .current).flatMap(\.events)
        #expect(events.count == 3)
        #expect(events.map(\.restoration) == [.manual, .failed, nil])
        #expect(events.first?.date == midnight.addingTimeInterval(120))
        #expect(events.last?.trigger == .background)
    }

    @Test func recoveryWithoutARunIsStillVisibleAndAutomatic() {
        let restored = UpdateOperationItem(token: "demo", appPath: "/Demo.app", bundleIdentifier: nil,
                                           preUpgradeVersion: "1", phase: .rolledBack,
                                           history: [.init(phase: .rolledBack, at: midnight)])
        let operation = UpdateOperation(id: UUID(), startedAt: midnight, trigger: .manual, items: [restored])
        let events = UpdateHistoryTimeline.days(runs: [], operations: [operation], calendar: .current).flatMap(\.events)
        #expect(events.map(\.restoration) == [.automatic])
        #expect(events.first?.date == midnight)
    }
}
