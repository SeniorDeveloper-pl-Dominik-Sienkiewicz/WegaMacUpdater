import Foundation
import Testing
import MacUpdaterCore
@testable import WegaMacUpdater

@Suite("Cleanup store batch pause")
@MainActor
struct CleanupStoreBatchPauseTests {
    @Test func anItemInUsePausesTheBatchThereWithItsProcessesAndNoRescan() async {
        let boundary = FakePauseBoundary()
        let intents = PauseFixtures.intents
        let store = CleanupStore(dependencies: boundary.dependencies)

        store.removeBatch(intents)
        await settle(store)

        #expect(store.phase == .idle, "idle, so the sheet can send the acknowledgement")
        #expect(store.pausedBatch == CleanupPausedBatch(
            stop: CleanupBatchStop(finding: intents[1].finding, outcome: .needsInUseAcknowledgement([PauseFixtures.process])),
            remaining: [intents[2]], removedCount: 1, removedAny: true
        ))
        #expect(boundary.removedIntents == Array(intents[0...1]))
        #expect(boundary.completedScans == 0)
        #expect(store.lastBatch == nil, "a pause is not the end of the batch")
    }

    @Test func resumingAcknowledgesOnlyTheStoppedItemAndEndsWithOneRescan() async {
        let boundary = FakePauseBoundary()
        let intents = PauseFixtures.intents
        let store = CleanupStore(dependencies: boundary.dependencies)
        store.removeBatch(intents)
        await settle(store)

        store.resumeBatch()
        await settle(store)

        #expect(boundary.removedIntents.map(\.finding.id) == [0, 1, 1, 2].map { intents[$0].finding.id })
        #expect(boundary.removedIntents.map(\.inUseAcknowledged) == [false, false, true, false])
        #expect(store.lastBatch == CleanupBatchResult(removedCount: 3, stop: nil))
        #expect(store.pausedBatch == nil)
        #expect(store.removalCount == 3)
        #expect(boundary.completedScans == 1)
        #expect(store.phase == .idle)
    }

    @Test func resumingRechecksTheReportForEachRemainingItem() async {
        let boundary = FakePauseBoundary()
        let intents = PauseFixtures.intentsEndingInAMapFinding
        boundary.persistedReport = PauseFixtures.report(intents.map(\.finding))
        let store = CleanupStore(dependencies: boundary.dependencies)
        store.removeBatch(intents)
        await settle(store)

        boundary.mapEnabled = false
        store.applyTCCMapSetting()
        store.resumeBatch()
        await settle(store)

        #expect(boundary.removedIntents.map(\.finding.id) == [0, 1, 1].map { intents[$0].finding.id },
                "the item the report dropped while paused never reaches the remover")
        #expect(store.lastBatch == CleanupBatchResult(
            removedCount: 2, stop: CleanupBatchStop(finding: intents[2].finding, outcome: .changedSinceScan)
        ))
        #expect(boundary.completedScans == 1)
    }

    @Test func aScanStartedWhilePausedDropsTheBatchAndNothingAfterTheStopIsRemoved() async {
        let boundary = FakePauseBoundary()
        let intents = PauseFixtures.intents
        let store = CleanupStore(dependencies: boundary.dependencies)
        store.removeBatch(intents)
        await settle(store)

        store.scan()
        await settle(store)
        store.resumeBatch()
        await settle(store)

        #expect(store.pausedBatch == nil)
        #expect(boundary.removedIntents == Array(intents[0...1]))
        #expect(boundary.completedScans == 1, "the user's scan is the batch's one rescan")
        #expect(store.removalCount == 1)
    }

    @Test func cancellingAPausedBatchRescansOnceOnlyWhenItRemovedSomething() async {
        let boundary = FakePauseBoundary()
        let intents = PauseFixtures.intents
        let store = CleanupStore(dependencies: boundary.dependencies)
        store.removeBatch(intents)
        await settle(store)

        store.cancelPausedBatch()
        await settle(store)

        #expect(store.pausedBatch == nil)
        #expect(store.lastBatch == CleanupBatchResult(
            removedCount: 1,
            stop: CleanupBatchStop(finding: intents[1].finding, outcome: .needsInUseAcknowledgement([PauseFixtures.process]))
        ))
        #expect(boundary.completedScans == 1)
        #expect(boundary.removedIntents == Array(intents[0...1]))

        let untouched = FakePauseBoundary()
        let other = CleanupStore(dependencies: untouched.dependencies)
        other.removeBatch(Array(intents[1...]))
        await settle(other)
        other.cancelPausedBatch()
        await settle(other)

        #expect(untouched.completedScans == 0, "nothing was removed, so nothing to rescan")
        #expect(other.lastBatch?.removedCount == 0)
    }

    @Test func aSingleRemovalRefusedWhileAPausedBatchHoldsRemovalsIsFollowedByOneRescan() async {
        let boundary = FakePauseBoundary()
        let intents = PauseFixtures.intents
        let single = PauseFixtures.intent(version: "2.1.323")
        boundary.persistedReport = PauseFixtures.report((intents + [single]).map(\.finding))
        boundary.outcomes[single.finding.id] = .notRemovable
        let store = CleanupStore(dependencies: boundary.dependencies)
        store.removeBatch(intents)
        await settle(store)

        store.remove(single)
        await settle(store)

        #expect(store.pausedBatch == nil)
        #expect(store.lastOutcome == .notRemovable)
        #expect(boundary.completedScans == 1)
        #expect(boundary.removedIntents == Array(intents[0...1]) + [single])
        #expect(store.phase == .idle)
    }

    @Test func aCancelledScanThatDroppedSuchABatchIsFollowedByOneRescan() async {
        let boundary = FakePauseBoundary()
        let intents = PauseFixtures.intents
        let store = CleanupStore(dependencies: boundary.dependencies)
        store.removeBatch(intents)
        await settle(store)

        boundary.holdNextScanUntilCancelled = true
        store.scan()
        await boundary.scanIsHeld()
        store.cancel()
        await settle(store)

        #expect(store.pausedBatch == nil)
        #expect(boundary.cancelledScans == 1)
        #expect(boundary.completedScans == 1)
        #expect(store.report == boundary.scanResult)
        #expect(store.lastScanCancelled == false)
        #expect(boundary.removedIntents == Array(intents[0...1]))
    }

    @Test func aBatchThatTakesOverFromAPausedOneCarriesItsOwedRescanIntoItsOwnPause() async {
        let boundary = FakePauseBoundary()
        let intents = PauseFixtures.intents
        let second = PauseFixtures.intent(version: "2.1.323")
        boundary.persistedReport = PauseFixtures.report((intents + [second]).map(\.finding))
        boundary.inUseUntilAcknowledged.insert(second.finding.id)
        let store = CleanupStore(dependencies: boundary.dependencies)
        store.removeBatch(intents)
        await settle(store)

        store.removeBatch([second])
        await settle(store)

        #expect(store.pausedBatch?.stop.finding == second.finding)
        #expect(store.pausedBatch?.removedAny == true, "the first batch's removal still needs its rescan")
        #expect(store.pausedBatch?.removedCount == 0)
        #expect(boundary.completedScans == 0, "a rescan now would drop the new pause")

        store.cancelPausedBatch()
        await settle(store)

        #expect(boundary.completedScans == 1)
        #expect(store.pausedBatch == nil)
    }

    /// Awaits the running operation and any operation it hands over to as it ends.
    private func settle(_ store: CleanupStore) async {
        while let task = store.task {
            await task.value
        }
    }
}

/// Values only; nothing here exists on disk and nothing reads the real home.
private enum PauseFixtures {
    static let home = URL(filePath: "/Users/cleanup-test", directoryHint: .isDirectory)

    static let shellPath = CleanupPathSnapshot(
        entries: ["/Users/cleanup-test/.local/bin", "/usr/bin"], ignoredEntries: [],
        shell: "zsh", capturedAt: Date(timeIntervalSince1970: 1_800_000_000), isApproximate: false
    )

    static let process = CleanupProcess(
        pid: 812, name: "claude",
        executablePath: "/Users/cleanup-test/.local/share/claude/versions/2.1.321/claude",
        arguments: ["--chrome-native-host"]
    )

    /// The middle item is in use until acknowledged.
    static let intents = ["2.1.320", "2.1.321", "2.1.322"].map { intent(version: $0) }

    /// As `intents`, but the last item comes from the Files and Folders map, so turning the map off
    /// takes it out of the report.
    static let intentsEndingInAMapFinding = Array(intents[0...1]) + [
        CleanupRemovalIntent(finding: finding(version: "2.1.322", detector: .tccMap), inUseAcknowledged: false),
    ]

    static func intent(version: String) -> CleanupRemovalIntent {
        CleanupRemovalIntent(finding: finding(version: version), inUseAcknowledged: false)
    }

    static func finding(version: String, detector: CleanupDetectorID = .versionDirectories) -> CleanupFinding {
        let url = URL(filePath: "/Users/cleanup-test/.local/share/claude/versions/\(version)", directoryHint: .isDirectory)
        return CleanupFinding(
            detector: detector, tool: "claude", path: url, realpath: url,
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

/// The store's system boundary, faked: every item answers `.removed` unless `outcomes` names
/// another answer, items in `inUseUntilAcknowledged` answer `.needsInUseAcknowledgement` until
/// they are sent acknowledged, a held scan waits until it is cancelled, and a completed rescan
/// returns an empty list.
@MainActor
private final class FakePauseBoundary {
    let coordinator = OperationCoordinator()
    var persistedReport: CleanupReport? = PauseFixtures.report(PauseFixtures.intents.map(\.finding))
    let scanResult = PauseFixtures.report([])
    var outcomes: [String: CleanupRemovalOutcome] = [:]
    var inUseUntilAcknowledged: Set<String> = [PauseFixtures.intents[1].finding.id]
    var mapEnabled = true
    /// The next scan signals `scanIsHeld()` and then waits until its task is cancelled.
    var holdNextScanUntilCancelled = false
    private let held = AsyncStream<Void>.makeStream()

    private(set) var removedIntents: [CleanupRemovalIntent] = []
    private(set) var completedScans = 0
    private(set) var cancelledScans = 0

    var dependencies: CleanupStoreDependencies {
        CleanupStoreDependencies(
            home: PauseFixtures.home,
            coordinator: coordinator,
            readPath: { .failed },
            approximatePath: { PauseFixtures.shellPath },
            scan: { _ in try await self.scan() },
            remove: { await self.remove($0) },
            loadReport: { self.persistedReport },
            saveReport: { _ in },
            loadPath: { PauseFixtures.shellPath },
            savePath: { _ in },
            tccMapEnabled: { self.mapEnabled }
        )
    }

    func scanIsHeld() async {
        var signals = held.stream.makeAsyncIterator()
        _ = await signals.next()
    }

    private func scan() async throws -> CleanupReport {
        if holdNextScanUntilCancelled {
            holdNextScanUntilCancelled = false
            held.continuation.yield()
            do {
                try await Task.sleep(for: .seconds(3_600))
            } catch {
                cancelledScans += 1
                throw error
            }
        }
        completedScans += 1
        return scanResult
    }

    private func remove(_ intent: CleanupRemovalIntent) -> CleanupRemovalOutcome {
        removedIntents.append(intent)
        if inUseUntilAcknowledged.contains(intent.finding.id), !intent.inUseAcknowledged {
            return .needsInUseAcknowledgement([PauseFixtures.process])
        }
        return outcomes[intent.finding.id] ?? .removed
    }
}
