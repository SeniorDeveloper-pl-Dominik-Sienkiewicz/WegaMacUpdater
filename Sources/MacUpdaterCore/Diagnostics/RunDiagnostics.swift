import Foundation

package struct RunDiagnostics: Sendable {
    package enum Issue: String, CaseIterable, Sendable {
        case permission, publisher, execution, stillOutdated, restored, restoreFailed, unconfirmed
    }

    package let counts: [Issue: Int]
    package let recurring: [Issue]
    package let text: String

    package init(runs: [UpdateJournalEntry]) {
        let recent = runs.suffix(UpdateRunJournal.capacity)
        var totals = [Issue: Int]()
        for run in recent {
            var issues = Set(run.items.compactMap { Self.issue($0.phase) })
            if run.needsAppManagementPermission { issues.insert(.permission) }
            for issue in issues { totals[issue, default: 0] += 1 }
        }
        counts = totals
        recurring = Issue.allCases.filter { totals[$0, default: 0] >= 2 }
        let lines = Issue.allCases.compactMap { issue in
            totals[issue].map { "\(issue.rawValue)=\($0)\n" }
        }
        text = "runs=\(recent.count)\n" + lines.joined()
    }

    private static func issue(_ phase: UpdateJournalItem.Phase) -> Issue? {
        switch phase {
        case .succeeded: nil
        case .blockedBeforeUpgrade, .publisherChanged, .publisherChangedAndRolledBack: .publisher
        case .executionFailed: .execution
        case .stillOutdated: .stillOutdated
        case .rolledBack: .restored
        case .rollbackFailed: .restoreFailed
        case .unconfirmed: .unconfirmed
        }
    }
}
