import Foundation
import MacUpdaterCore
import Testing

@Suite("Update review summary")
struct UpdateReviewSummaryTests {
    @Test func sumsKnownDownloadsAndCountsMissingEvidenceAcrossAllSources() {
        let summary = UpdateReviewSummary(rows: [
            row("c:A", size: .known(bytes: 120)),
            row("c:B", size: .known(bytes: 30)),
            row("f:C"),
        ])
        #expect(summary.knownBytes == 150)
        #expect(summary.knownDownloadCount == 2)
        #expect(summary.unknownDownloadCount == 1)
        #expect(summary.targetCount == 3)
    }

    @Test func preservesUnknownAndInvalidSizesAndNeverOverflows() {
        let summary = UpdateReviewSummary(rows: [
            row("c:A", size: .known(bytes: .max)),
            row("c:B", size: .known(bytes: 1)),
            row("c:C", size: .known(bytes: -1)),
            row("c:D", size: .failed(reason: "offline")),
            row("c:E", size: .unknown),
        ])
        #expect(summary.knownBytes == nil)
        #expect(summary.knownDownloadCount == 2)
        #expect(summary.unknownDownloadCount == 3)
        #expect(summary.targetCount == 5)
    }

    @Test func distinguishesPlannedProtectionFromPriorBackupsAndUnconfirmedCoverage() {
        let path = "/Applications/Example.app"
        let now = Date(timeIntervalSince1970: 100)
        let backup = UndoableUpdate(operationID: UUID(), token: "A", appPath: path, restoredVersion: "1",
                                    updatedAt: now, expiresAt: now.addingTimeInterval(60))
        let rows = [
            UpdateReviewSummary.Row(key: "c:A", size: nil, protection: .planned,
                                    hasPriorBackup: UpdateReviewSummary.hasPriorBackup(
                                        token: "A", appPath: path, updates: [backup], now: now)),
            row("c:B", protection: .checking),
            row("f:C", protection: .unavailable),
        ]
        let summary = UpdateReviewSummary(rows: rows)
        #expect(summary.plannedBackupCount == 1)
        #expect(summary.pendingBackupCount == 1)
        #expect(summary.unprotectedCount == 1)
        #expect(summary.priorBackupCount == 1)
        #expect(!UpdateReviewSummary.hasPriorBackup(token: "A", appPath: "/Other/Example.app", updates: [backup], now: now))
        #expect(!UpdateReviewSummary.hasPriorBackup(token: "B", appPath: path, updates: [backup], now: now))
        #expect(!UpdateReviewSummary.hasPriorBackup(token: "A", appPath: path, updates: [backup], now: now.addingTimeInterval(61)))
        #expect(!UpdateReviewSummary.hasPriorBackup(token: "A", appPath: nil, updates: [backup], now: now))
    }

    @Test func reportsInteractionsSeparatelyAndRecomputesWhenRowsAreRemoved() {
        let app = UpdateReviewSummary.Row(key: "m:app", size: nil, protection: .planned,
                                          mayNeedRestart: true, mayNeedAuthorization: true, takeover: true)
        let mas = UpdateReviewSummary.Row(key: "a:123", size: nil, protection: .unavailable,
                                          mayNeedAuthorization: true)
        let all = UpdateReviewSummary(rows: [app, mas, app])
        #expect(all.targetCount == 2)
        #expect(all.restartCount == 1)
        #expect(all.authorizationCount == 2)
        #expect(all.takeoverCount == 1)

        let remaining = UpdateReviewSummary(rows: [mas])
        #expect(remaining.targetCount == 1)
        #expect(remaining.restartCount == 0)
        #expect(remaining.authorizationCount == 1)
        #expect(remaining.takeoverCount == 0)
        #expect(UpdateReviewSummary(rows: []).targetCount == 0)
    }

    private func row(
        _ key: String, size: DownloadSizeProbeResult? = nil,
        protection: UpdateReviewSummary.Protection = .unavailable
    ) -> UpdateReviewSummary.Row {
        .init(key: key, size: size, protection: protection)
    }
}
