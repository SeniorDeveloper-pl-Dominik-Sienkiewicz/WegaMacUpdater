import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Anonymous diagnostics for update runs")
struct RunDiagnosticsTests {
    private func run(_ phases: [UpdateJournalItem.Phase], permission: Bool = false) -> UpdateJournalEntry {
        UpdateJournalEntry(finishedAt: Date(timeIntervalSince1970: 12345), trigger: .manual,
                           items: phases.map {
            UpdateJournalItem(name: "private-name", kind: "private-source", phase: $0, upgraded: false,
                              rolledBack: false, publisherChanged: false, previousVersion: "11.22.33", operationID: UUID())
        }, needsAppManagementPermission: permission)
    }

    @Test func repeatsRequireTwoRunsEvenForMultipleSymptomsInOneRun() {
        let first = run([.executionFailed, .executionFailed, .blockedBeforeUpgrade, .publisherChanged], permission: true)
        let second = run([.publisherChangedAndRolledBack, .stillOutdated, .rollbackFailed, .rolledBack, .succeeded, .unconfirmed],
                         permission: true)
        #expect(RunDiagnostics(runs: [first]).recurring.isEmpty)
        let report = RunDiagnostics(runs: [first, second])
        #expect(report.recurring == [.permission, .publisher])
        #expect(report.counts[.execution] == 1)
        #expect(report.counts[.unconfirmed] == 1)
        #expect(report.counts[.stillOutdated] == 1)
        #expect(report.counts[.restoreFailed] == 1)
        #expect(report.counts[.restored] == 1)
    }

    @Test func exportContainsOnlyAggregateCounts() {
        let report = RunDiagnostics(runs: [run([.executionFailed, .succeeded]), run([.executionFailed])])
        #expect(report.text == "runs=2\nexecution=2\n")
        #expect(RunDiagnostics(runs: []).text == "runs=0\n")
    }

    @Test func aProblemOutsideTheLastFortyRunsDoesNotCount() {
        let middle = Array(repeating: run([.succeeded]), count: 39)
        let report = RunDiagnostics(runs: [run([.executionFailed])] + middle + [run([.executionFailed])])
        #expect(report.text == "runs=40\nexecution=1\n")
        #expect(report.recurring.isEmpty)
    }
}
