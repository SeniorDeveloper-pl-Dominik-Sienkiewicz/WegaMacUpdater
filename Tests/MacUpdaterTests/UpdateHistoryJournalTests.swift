import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Durable local update history")
struct UpdateHistoryJournalTests {
    private let time = Date(timeIntervalSince1970: 1_785_000_000)

    private func withJournal(_ check: (URL, UpdateRunJournal) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = directory.appendingPathComponent("history.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        try check(file, UpdateRunJournal(fileURL: file))
    }

    private func entry(operationID: UUID, verdict: ItemUpdateVerdict = .succeeded) -> UpdateJournalEntry {
        let outcome = ItemUpdateOutcome(key: "c:editor", name: "editor", kind: .cask, verdict: verdict)
        return UpdateJournalEntry(
            summary: .init(items: [outcome], diagnostics: [], needsSudoPassword: false),
            trigger: .background, finishedAt: time,
            metadata: ["c:editor": .init(previousVersion: "1.0", installedVersion: "2.0-beta.3", operationID: operationID)]
        )
    }

    @Test func missingLegacyAndBrokenFilesRemainDistinct() throws {
        try withJournal { file, journal in
            #expect(journal.history() == .loaded([]))
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let legacy = """
            [{"finishedAt":"2026-03-10T12:12:00Z","trigger":"manual","needsAppManagementPermission":false,
              "items":[{"kind":"cask","name":"editor","phase":"succeeded","upgraded":true,"rolledBack":false,"publisherChanged":false}]}]
            """
            try Data(legacy.utf8).write(to: file)
            let item = try #require(journal.entries().first?.items.first)
            #expect(item.previousVersion == nil && item.installedVersion == nil && item.operationID == nil)
            #expect(item.restoredAt == nil && item.restoreFailedAt == nil)
            let broken = Data("[{".utf8)
            try broken.write(to: file)
            #expect(journal.history() == .unreadable)
            #expect(journal.entries().isEmpty)
            journal.record(entry(operationID: UUID()))
            #expect(try Data(contentsOf: file) == broken)
            #expect(UpdateRunJournal(fileURL: file.deletingLastPathComponent()).history() == .unreadable)
        }
    }

    @Test func decodedVersionsMustPassTheSameChecksAsNewEntries() throws {
        let data = Data("""
        [{"kind":"cask","name":"editor","phase":"unconfirmed","upgraded":false,"rolledBack":false,
          "publisherChanged":false,"previousVersion":"1.0","installedVersion":"9.9"},
         {"kind":"cask","name":"editor","phase":"succeeded","upgraded":true,"rolledBack":false,
          "publisherChanged":false,"previousVersion":"/Demo/Other.app","installedVersion":"2.0 build output"}]
        """.utf8)
        let rows = try JSONDecoder().decode([UpdateJournalItem].self, from: data)
        #expect(rows.first?.previousVersion == "1.0")
        #expect(rows.first?.installedVersion == nil)
        #expect(rows.last?.previousVersion == nil && rows.last?.installedVersion == nil)
    }

    @Test func fortyOneRunsRetainFortyWithPrivatePermissions() throws {
        try withJournal { file, journal in
            let ids = (0..<41).map { _ in UUID() }
            for id in ids { journal.record(entry(operationID: id)) }
            let items = UpdateRunJournal(fileURL: file).entries().flatMap(\.items)
            #expect(items.compactMap(\.operationID) == Array(ids.dropFirst()))
            #expect(items.last?.previousVersion == "1.0")
            #expect(items.last?.installedVersion == "2.0-beta.3")
            let fileAttributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let directoryAttributes = try FileManager.default.attributesOfItem(atPath: file.deletingLastPathComponent().path)
            #expect(fileAttributes[.posixPermissions] as? Int == 0o600)
            #expect(directoryAttributes[.posixPermissions] as? Int == 0o700)
        }
    }

    @Test func unconfirmedAndUnsafeValuesCannotBecomeInstalledVersions() throws {
        for verdict in [ItemUpdateVerdict.notVerified, .stillOutdated, .executionFailed, .rollbackFailed] {
            #expect(entry(operationID: UUID(), verdict: verdict).items.first?.installedVersion == nil)
        }
        let item = UpdateJournalItem(name: "editor", kind: "manual", phase: .succeeded, upgraded: true, rolledBack: false,
                                     publisherChanged: false, previousVersion: "/Users/demo/1", installedVersion: "2\noutput")
        #expect(item.previousVersion == nil && item.installedVersion == nil)
    }

    @Test func manualRestoreBelongsOnlyToTheExactOperationAndDoesNotConsumeCapacity() throws {
        try withJournal { file, journal in
            let id = UUID()
            journal.record(entry(operationID: UUID()))
            journal.record(entry(operationID: id))
            #expect(!journal.recordRestore(operationID: id, token: "other", succeeded: true, at: time))
            #expect(journal.recordRestore(operationID: id, token: "editor", succeeded: false, at: time))
            let restored = time.addingTimeInterval(60)
            #expect(journal.recordRestore(operationID: id, token: "editor", succeeded: true, at: restored))
            #expect(!journal.recordRestore(operationID: id, token: "editor", succeeded: true, at: restored.addingTimeInterval(60)))
            let rows = UpdateRunJournal(fileURL: file).entries()
            #expect(rows.count == 2)
            #expect(rows.first?.items.first?.restoredAt == nil)
            #expect(rows.last?.items.first?.restoreFailedAt == time)
            #expect(rows.last?.items.first?.restoredAt == restored)
            #expect(rows.last?.items.first?.phase == .succeeded)
        }
    }

    @Test func duplicateLinksCannotAttributeARestoreToTheWrongRun() throws {
        try withJournal { _, journal in
            let id = UUID()
            journal.record(entry(operationID: id))
            journal.record(entry(operationID: id))
            #expect(!journal.recordRestore(operationID: id, token: "editor", succeeded: true, at: time))
            #expect(journal.entries().flatMap(\.items).allSatisfy { $0.restoredAt == nil })
        }
    }

    @Test func independentWritersPreserveAllCompletedRuns() throws {
        try withJournal { file, journal in
            let rows = (0..<12).map { _ in entry(operationID: UUID()) }
            DispatchQueue.concurrentPerform(iterations: rows.count) { index in
                UpdateRunJournal(fileURL: file).record(rows[index])
            }
            let recorded = journal.entries().flatMap(\.items).compactMap(\.operationID)
            #expect(Set(recorded) == Set(rows.flatMap(\.items).compactMap(\.operationID)))
        }
    }

    @Test func localFieldsDoNotChangeDiagnosticArchiveBytes() {
        let original = UpdateJournalItem(name: "editor", kind: "cask", phase: .succeeded, upgraded: true,
                                         rolledBack: false, publisherChanged: false)
        let local = UpdateJournalItem(name: "editor", kind: "cask", phase: .succeeded, upgraded: true,
                                      rolledBack: false, publisherChanged: false, previousVersion: "1.0",
                                      installedVersion: "2.0", operationID: UUID(), restoredAt: time, restoreFailedAt: time)
        func archive(_ item: UpdateJournalItem) -> Data {
            let history = UpdateJournalEntry(finishedAt: time, trigger: .manual, items: [item])
            let snapshot = DiagnosticsSnapshot(
                generatedAt: time, appVersion: "1", appBuild: "1", bundleIdentifier: "app.demo", osVersion: "26",
                architecture: "arm64", processorCount: 1, managers: [],
                helper: .init(status: "enabled", expectedVersion: "1", reportedVersion: "1", teamIDConfigured: true, bundle: "ok"),
                schedule: .init(interval: "daily", lastCheck: nil, nextCheck: nil, lastCheckFailed: false,
                                launchAtLogin: false, backgroundUpdatesEnabled: false),
                lastScanAt: nil, lastScanComplete: false, sourceResults: [], freeDiskBytes: nil, signatures: [],
                appManagementPermission: "granted", history: [history], logFiles: [], logWriteFailureCount: 0
            )
            return DiagnosticsBundle.zipData(snapshot)
        }
        #expect(archive(local) == archive(original))
    }
}
