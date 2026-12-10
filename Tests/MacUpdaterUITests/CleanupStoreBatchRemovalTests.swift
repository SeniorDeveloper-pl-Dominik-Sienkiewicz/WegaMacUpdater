import Foundation
import Testing
import MacUpdaterCore
@testable import WegaMacUpdater

@Suite("Cleanup store batch removal")
@MainActor
struct CleanupStoreBatchRemovalTests {
    @Test func removesTheSelectedItemsInTheirOrderThroughTheGuardedRemover() async {
        let boundary = FakeBatchRemovalBoundary()
        let store = CleanupStore(dependencies: boundary.dependencies)
        let intents = BatchFixtures.intents

        store.removeBatch(intents)
        await store.task?.value

        #expect(boundary.removedIntents == intents)
        #expect(boundary.removedIntents.allSatisfy { !$0.inUseAcknowledged })
        #expect(intents.map { CleanupStore.removalLogLine(for: $0.finding, home: BatchFixtures.home) } == [
            "Porządki: usunięto ~/.local/share/claude/versions/2.1.320 (trash)",
            "Porządki: usunięto ~/.local/share/claude/versions/2.1.321 (trash)",
            "Porządki: usunięto ~/.local/share/claude/versions/2.1.322 (trash)",
        ])
    }

    @Test func phaseNamesTheCurrentItemAndTheCountGrowsByOnePerRemoval() async {
        let boundary = FakeBatchRemovalBoundary()
        let store = CleanupStore(dependencies: boundary.dependencies)
        boundary.store = store
        let ids = BatchFixtures.intents.map(\.finding.id)

        store.removeBatch(BatchFixtures.intents)
        #expect(store.phase == .removing(findingID: ids[0]))
        await store.task?.value

        #expect(boundary.seenAtRemoval.map(\.phase) == ids.map { .removing(findingID: $0) })
        #expect(boundary.seenAtRemoval.map(\.removalCount) == [0, 1, 2])
        #expect(store.removalCount == 3)
        #expect(store.phase == .idle)
    }

    @Test func stopsAtTheFirstOutcomeThatIsNotRemovedNamesThatItemAndRescansOnce() async {
        let boundary = FakeBatchRemovalBoundary()
        let intents = BatchFixtures.intents
        boundary.outcomes[intents[1].finding.id] = .nowRequiredBy(["gemini-cli"])
        let store = CleanupStore(dependencies: boundary.dependencies)

        store.removeBatch(intents)
        await store.task?.value

        #expect(boundary.removedIntents == Array(intents[0...1]), "the item after the stop is never sent")
        #expect(store.lastBatch == CleanupBatchResult(
            removedCount: 1, stop: CleanupBatchStop(finding: intents[1].finding, outcome: .nowRequiredBy(["gemini-cli"]))
        ))
        #expect(store.removalCount == 1)
        #expect(boundary.scanCount == 1)
        #expect(store.report == boundary.scanResult, "the refreshed list shows what is left")
    }

    @Test func stopsWithChangedSinceScanWhenTheReportNoLongerBacksAnItem() async {
        let boundary = FakeBatchRemovalBoundary()
        let intents = BatchFixtures.intents
        boundary.persistedReport = BatchFixtures.report(intents.map(\.finding).filter { $0 != intents[1].finding })
        let store = CleanupStore(dependencies: boundary.dependencies)

        store.removeBatch(intents)
        await store.task?.value

        #expect(boundary.removedIntents == [intents[0]], "an item the report no longer backs never reaches the remover")
        #expect(store.lastBatch?.stop == CleanupBatchStop(finding: intents[1].finding, outcome: .changedSinceScan))
        #expect(store.lastBatch?.removedCount == 1)
        #expect(boundary.scanCount == 1)
    }

    @Test func doesNotRescanWhenTheFirstItemFails() async {
        let boundary = FakeBatchRemovalBoundary()
        let intents = BatchFixtures.intents
        boundary.outcomes[intents[0].finding.id] = .failed("CleanupTrashError.denied")
        let previous = boundary.persistedReport
        let store = CleanupStore(dependencies: boundary.dependencies)

        store.removeBatch(intents)
        await store.task?.value

        #expect(boundary.removedIntents == [intents[0]])
        #expect(store.lastBatch == CleanupBatchResult(
            removedCount: 0, stop: CleanupBatchStop(finding: intents[0].finding, outcome: .failed("CleanupTrashError.denied"))
        ))
        #expect(boundary.scanCount == 0)
        #expect(store.removalCount == 0)
        #expect(store.report == previous)
        #expect(store.phase == .idle)
    }

    @Test func isRefusedWhileAScanIsRunning() async {
        let boundary = FakeBatchRemovalBoundary()
        let store = CleanupStore(dependencies: boundary.dependencies)

        store.scan()
        store.removeBatch(BatchFixtures.intents)
        #expect(store.phase == .scanning)
        await store.task?.value

        #expect(boundary.removedIntents.isEmpty)
        #expect(store.lastBatch == nil)
        #expect(store.removalCount == 0)
        #expect(boundary.scanCount == 1, "only the user's own scan ran")
    }

    @Test func aCompletedBatchExposesTheRemovedCountAfterOneRescan() async {
        let boundary = FakeBatchRemovalBoundary()
        let store = CleanupStore(dependencies: boundary.dependencies)

        store.removeBatch(BatchFixtures.intents)
        await store.task?.value

        #expect(store.lastBatch == CleanupBatchResult(removedCount: 3, stop: nil))
        #expect(boundary.scanCount == 1)
        #expect(store.report == boundary.scanResult)
        #expect(store.phase == .idle)
    }

    @Test func theStopIsLoggedWithTheTildePathAndNeverTheProcessArguments() {
        let finding = BatchFixtures.intents[1].finding
        let stops = [
            CleanupBatchStop(finding: finding, outcome: .needsInUseAcknowledgement([BatchFixtures.processWithToken])),
            CleanupBatchStop(finding: finding, outcome: .nowRequiredBy(["gemini-cli"])),
            CleanupBatchStop(finding: finding, outcome: .failed("CleanupTrashError.denied")),
        ]

        let lines = stops.map { CleanupStore.batchStopLogLine(for: $0, home: BatchFixtures.home) }

        #expect(lines == [
            "Porządki: zatrzymano na ~/.local/share/claude/versions/2.1.321 (in use)",
            "Porządki: zatrzymano na ~/.local/share/claude/versions/2.1.321 (now required)",
            "Porządki: zatrzymano na ~/.local/share/claude/versions/2.1.321 (failed: CleanupTrashError.denied)",
        ])
        #expect(lines.allSatisfy { !$0.contains("secret") && !$0.contains("/Users/") })
    }
}

/// Values only; nothing here exists on disk and nothing reads the real home.
private enum BatchFixtures {
    static let home = URL(filePath: "/Users/cleanup-test", directoryHint: .isDirectory)

    static let shellPath = CleanupPathSnapshot(
        entries: ["/Users/cleanup-test/.local/bin", "/usr/bin"], ignoredEntries: [],
        shell: "zsh", capturedAt: Date(timeIntervalSince1970: 1_800_000_000), isApproximate: false
    )

    static let processWithToken = CleanupProcess(
        pid: 812, name: "claude",
        executablePath: "/Users/cleanup-test/.local/share/claude/versions/2.1.321/claude",
        arguments: ["--chrome-native-host", "--token=secret-value"]
    )

    static let intents = ["2.1.320", "2.1.321", "2.1.322"].map {
        CleanupRemovalIntent(finding: finding(version: $0), inUseAcknowledged: false)
    }

    static func finding(version: String) -> CleanupFinding {
        let url = URL(filePath: "/Users/cleanup-test/.local/share/claude/versions/\(version)", directoryHint: .isDirectory)
        return CleanupFinding(
            detector: .versionDirectories, tool: "claude", path: url, realpath: url,
            source: .nativeVersionDirectory(tool: "claude"), version: version, size: 307_000_000,
            status: .unused, reason: .olderVersion(current: "2.1.325"), action: .trash([url]),
            risk: .low, bucket: .safe, identity: CleanupFileIdentity(device: 1, inode: 42)
        )
    }

    static func report(_ findings: [CleanupFinding]) -> CleanupReport {
        CleanupReport(
            createdAt: Date(timeIntervalSince1970: 1_800_000_000), path: shellPath,
            findings: findings, notes: [], skippedProtected: []
        )
    }
}

/// The store's system boundary, faked: the report on screen backs every batch item, each item
/// answers `.removed` unless `outcomes` names another answer, and the rescan returns an empty list.
@MainActor
private final class FakeBatchRemovalBoundary {
    struct SeenAtRemoval {
        let phase: CleanupStore.Phase?
        let removalCount: Int?
    }

    let coordinator = OperationCoordinator()
    var persistedReport: CleanupReport? = BatchFixtures.report(BatchFixtures.intents.map(\.finding))
    let scanResult = BatchFixtures.report([])
    var outcomes: [String: CleanupRemovalOutcome] = [:]
    /// Read at each removal, so a test sees what the store published while that item ran.
    weak var store: CleanupStore?

    private(set) var removedIntents: [CleanupRemovalIntent] = []
    private(set) var seenAtRemoval: [SeenAtRemoval] = []
    private(set) var scanCount = 0

    var dependencies: CleanupStoreDependencies {
        CleanupStoreDependencies(
            home: BatchFixtures.home,
            coordinator: coordinator,
            readPath: { .failed },
            approximatePath: { BatchFixtures.shellPath },
            scan: { _ in await self.scan() },
            remove: { await self.remove($0) },
            loadReport: { self.persistedReport },
            saveReport: { _ in },
            loadPath: { BatchFixtures.shellPath },
            savePath: { _ in }
        )
    }

    private func scan() -> CleanupReport {
        scanCount += 1
        return scanResult
    }

    private func remove(_ intent: CleanupRemovalIntent) -> CleanupRemovalOutcome {
        removedIntents.append(intent)
        seenAtRemoval.append(SeenAtRemoval(phase: store?.phase, removalCount: store?.removalCount))
        return outcomes[intent.finding.id] ?? .removed
    }
}
