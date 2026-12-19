import Foundation
import MacUpdaterCore

/// A rescan can confirm that a package left the outdated list without reporting its installed version.
enum UpdateJournalProjection {
    static func manual(
        _ summary: UpdateRunSummary, report: UpdateRunReport,
        versionAt: (URL) -> String? = UpdateOperationRecoveryPlan.bundleShortVersion(at:)
    ) -> UpdateJournalEntry {
        var metadata: [String: UpdateJournalMetadata] = [:]
        for entry in report.entries where entry.verdict != nil {
            let regularCask = entry.kind == .cask && entry.key == UpdatePlanner.key(name: entry.name, kind: .cask)
            let operation = report.replacementOperations[entry.key] ?? (regularCask ? report.caskOperationID : nil)
            let confirmed = entry.result == .updated || entry.result == .publisherReview
            metadata[entry.key] = UpdateJournalMetadata(
                previousVersion: entry.from,
                installedVersion: confirmed ? entry.appPath.flatMap(versionAt) : nil,
                operationID: operation
            )
        }
        return UpdateJournalEntry(summary: summary, trigger: .manual, finishedAt: report.finishedAt, metadata: metadata)
    }

    static func background(
        _ summary: UpdateRunSummary, operation: UpdateOperation, finishedAt: Date,
        versionAt: (URL) -> String? = UpdateOperationRecoveryPlan.bundleShortVersion(at:)
    ) -> UpdateJournalEntry {
        let byToken = Dictionary(grouping: operation.items, by: \.token)
        var metadata: [String: UpdateJournalMetadata] = [:]
        for item in summary.items where item.kind == .cask {
            guard let matches = byToken[item.name], matches.count == 1, let original = matches.first else { continue }
            metadata[item.key] = UpdateJournalMetadata(
                previousVersion: original.preUpgradeVersion,
                installedVersion: item.verdict == .succeeded ? versionAt(URL(fileURLWithPath: original.appPath)) : nil,
                operationID: operation.id
            )
        }
        return UpdateJournalEntry(summary: summary, trigger: .background, finishedAt: finishedAt, metadata: metadata)
    }

    static func external(_ handoff: ManualOutdatedApp, checks: [InstallationCheck]) -> UpdateJournalItem {
        let installation = InstallationIdentity(path: handoff.path)
        let check = checks.last { InstallationIdentity(path: $0.path) == installation }
        let matches = handoff.bundleIdentifier != nil && check?.bundleIdentifier == handoff.bundleIdentifier
        return UpdateJournalItem(
            name: handoff.name, kind: "manual", phase: .succeeded,
            upgraded: true, rolledBack: false, publisherChanged: false,
            previousVersion: handoff.installedVersion, installedVersion: matches ? check?.version : nil
        )
    }
}
