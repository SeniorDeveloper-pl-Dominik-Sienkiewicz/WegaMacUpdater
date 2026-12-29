import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

/// The journal keeps the names of a plugin and its catalog, which can equal those of a private
/// repository. They stay on this Mac.
@Suite("AI operations in what leaves this Mac")
struct AIToolsOperationExportTests {
    private static let time = AIToolsPlanSamples.checkedAt
    private static let markers = ["marker-tool", "marker-catalog", "marker-host", "marker-arg", "marker-home"]

    private final class FakeStorage: UpdateJournalStorage {
        private let state = Mutex<(data: Data?, refusesWrites: Bool)>((nil, false))
        var text: String { state.withLock { $0.data.map { String(decoding: $0, as: UTF8.self) } ?? "" } }

        func refuseWrites() { state.withLock { $0.refusesWrites = true } }
        func read() -> Data? { state.withLock { $0.data } }
        func write(_ data: Data) throws {
            try state.withLock {
                if $0.refusesWrites {
                    throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: "/Users/marker-home/file"])
                }
                $0.data = data
            }
        }
    }

    private func bundle(log: String) -> [DiagnosticsArchiveEntry] {
        DiagnosticsBundle.entries(DiagnosticsSnapshot(
            runtime: .init(generatedAt: Self.time, appVersion: "1", appBuild: "1", bundleIdentifier: "sample",
                           osVersion: "26", architecture: "arm64", processorCount: 1),
            managers: [],
            helper: .init(status: "enabled", expectedVersion: "1", reportedVersion: nil, teamIDConfigured: true),
            schedule: .init(interval: "daily", lastCheck: nil, nextCheck: nil, lastCheckFailed: false,
                            launchAtLogin: false, backgroundUpdatesEnabled: false),
            scan: .init(lastScanAt: nil, complete: false, sourceResults: []),
            system: .init(freeDiskBytes: nil, signatures: [], appManagementPermission: "granted"),
            artifacts: .init(history: [], logFiles: [.init(name: "wega.log", contents: log)], logWriteFailureCount: 0)
        )) { LogRedaction.redactForExport($0, userNames: []) }
    }

    private func expectNoMarker(in entries: [DiagnosticsArchiveEntry]) {
        for entry in entries {
            for marker in Self.markers {
                #expect(entry.text?.contains(marker) == false, "\(marker) in \(entry.name)")
            }
        }
    }

    @MainActor
    @Test func savedOperationAndItsFailedWriteLeaveOnlyAnIdentifierInTheBundle() async throws {
        let storage = FakeStorage()
        let journal = AIToolsOperationJournal(storage: storage)
        let id = try await journal.start(AIToolsPlanSamples.plan(
            key: "marker-tool@marker-catalog",
            source: AIToolsCatalogSource(kind: .git, address: "marker-host.example/marker-arg")
        ), at: Self.time)
        #expect(storage.text.contains("marker-tool@marker-catalog"))
        storage.refuseWrites()
        _ = try? await journal.finish(id, as: .updated, at: Self.time)
        await Task.yield()

        let log = LogStore.shared.entries.map(\.fileText).filter { $0.contains(id.uuidString) }
        #expect(log.count == 1)
        let entries = bundle(log: log.joined(separator: "\n"))
        #expect(entries.contains { $0.text?.contains(id.uuidString) == true })
        #expect(entries.map(\.name) == ["report.txt", "update-history.txt", "logs/wega.log"])
        expectNoMarker(in: entries)
    }

    /// `ProcessRunner` writes the command line of a failed command into `wega.log`.
    @Test(arguments: [
        "plugin update marker-tool@marker-catalog --scope user --json",
        "plugin marketplace update marker-catalog --json",
    ])
    func argumentsOfAFailedClaudeCommandDoNotLeave(arguments: String) throws {
        let entry = LogEntry(
            date: Self.time, level: .debug, category: .process, message: "claude exited 1",
            detail: ProcessRunner.exitLogDetail(
                command: "claude " + arguments, exitCode: 1, stderr: "marker-arg", logging: .suppressed
            )
        )
        #expect(entry.fileText.contains("marker-catalog"))

        let entries = bundle(log: entry.fileText + "\nnext line")
        expectNoMarker(in: entries)
        let log = try #require(entries.last?.text)
        #expect(log.contains("claude exited 1") && log.contains("exit: 1") && log.contains("next line"))
    }
}
