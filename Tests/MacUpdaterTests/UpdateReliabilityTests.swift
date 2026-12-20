import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Reliability over recorded update attempts")
struct UpdateReliabilityTests {
    private func item(_ name: String, _ kind: String, _ phase: UpdateJournalItem.Phase) -> UpdateJournalItem {
        UpdateJournalItem(name: name, kind: kind, phase: phase, upgraded: phase == .succeeded,
                          rolledBack: phase == .rolledBack, publisherChanged: phase == .publisherChanged)
    }

    private func run(_ items: [UpdateJournalItem], at time: TimeInterval) -> UpdateJournalEntry {
        UpdateJournalEntry(finishedAt: Date(timeIntervalSinceReferenceDate: time), trigger: .manual, items: items)
    }

    @Test func separatesPackagesAndSourcesAndKeepsInconclusiveAttemptsDistinct() throws {
        let history = UpdateReliability(runs: [
            run([item("shared", "cask", .rolledBack), item("shared", "npm", .succeeded),
                 item("other", "formula", .unconfirmed), item("shop", "mas", .stillOutdated)], at: 20),
            run([item("shared", "cask", .executionFailed), item("shop", "appStore", .succeeded)], at: 10),
        ])
        let brew = try #require(history.sources.first { $0.source == "Homebrew" })
        #expect(brew.attempts == 3)
        #expect(brew.failures == 2)
        #expect(brew.unconfirmed == 1)
        #expect(history.sources.count == 3)
        #expect(history.apps.count == 4)
        let shop = try #require(history.apps.first { $0.name == "shop" })
        #expect(shop.failures == 1 && shop.attempts == 2)
        #expect(history.apps.first?.name == "shared")
        #expect(history.apps.first?.failures == 2)
        #expect(history.apps.first?.lastFailure == Date(timeIntervalSinceReferenceDate: 20))
    }

    @Test func securityStopsAndPublisherChangesAreNotCountedAsFailedInstalls() throws {
        let history = UpdateReliability(runs: [
            run([item("one", "cask", .blockedBeforeUpgrade), item("two", "cask", .publisherChanged),
                 item("three", "cask", .publisherChangedAndRolledBack), item("four", "cask", .rollbackFailed)], at: 10),
        ])
        let stats = try #require(history.sources.first)
        #expect(stats.attempts == 4)
        #expect(stats.failures == 2)
        #expect(stats.review == 2)
        #expect(UpdateReliability(runs: []).sources.isEmpty)
    }
}
