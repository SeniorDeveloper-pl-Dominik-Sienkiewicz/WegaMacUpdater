import Foundation
import MacUpdaterCore
import Testing

@testable import WegaMacUpdater

@Suite("Update run activity")
struct UpdateRunActivityTests {
    private let formula = OutdatedItem(key: "f:git", name: "git", from: "1", to: "2", kind: .formula)
    private let tool = OutdatedItem(key: "f:node", name: "node", from: "1", to: "2", kind: .formula)
    private let storeApp = OutdatedItem(key: "a:123", name: "Example App", from: "1", to: "2", kind: .appStore)
    private let cask = OutdatedItem(key: "c:example", name: "example", from: "1", to: "2", kind: .cask)
    private let npm = OutdatedItem(key: "n:typescript", name: "typescript", from: "1", to: "2", kind: .npm)

    @Test func concurrentBatchesAndRowsRetainEveryActiveName() {
        let board = UpdateRunBoard(
            startedAt: .now, planned: Set([formula, tool, storeApp, cask, npm].map(\.key)),
            rows: [cask.key: .installing, npm.key: .waiting],
            lanes: [.formulae: .installing, .appStore: .installing],
            items: [formula, tool, storeApp, cask, npm]
        )
        let activity = UpdateRunActivity(board: board, progress: nil, isStopping: false, isCheckingResult: false)
        #expect(activity.activeItems.map(\.key) == [formula.key, tool.key, storeApp.key, cask.key])
        #expect(activity.waitingCount == 1)
        #expect(activity.knownDownloadToken == nil)
    }

    @Test func verificationIsSeparateFromActiveWorkAndDoesNotConfirmSuccess() {
        let board = UpdateRunBoard(
            startedAt: .now, planned: [cask.key, npm.key],
            rows: [cask.key: .installedChecking, npm.key: .installing],
            items: [cask, npm]
        )
        let activity = UpdateRunActivity(board: board, progress: nil, isStopping: false, isCheckingResult: false)
        #expect(activity.activeItems == [npm])
        #expect(activity.checkingItems == [cask])
        #expect(activity.phase == .installing)
        #expect(activity.completedCount == 0)
        let rescan = UpdateRunActivity(board: board, progress: nil, isStopping: false, isCheckingResult: true)
        #expect(rescan.phase == .checkingResult)
        #expect(rescan.activeItems.isEmpty)
    }

    @Test func rollingBackPackageDoesNotHideAnotherActiveInstallation() {
        let board = UpdateRunBoard(
            startedAt: .now, planned: [cask.key, npm.key],
            rows: [cask.key: .installedChecking, npm.key: .installing],
            items: [cask, npm], rollingBack: [cask.key]
        )
        let activity = UpdateRunActivity(board: board, progress: nil, isStopping: false, isCheckingResult: false)
        #expect(activity.phase == .rollingBack)
        #expect(activity.rollingBackItems == [cask])
        #expect(activity.activeItems == [npm])
        #expect(activity.checkingItems.isEmpty)
    }

    @Test @MainActor func rollbackObserverClosesEvenWhenRestorationFails() async {
        enum RestoreError: Error { case expected }
        var dependencies = CaskRollbackGuard.Dependencies.live
        dependencies.bundleIdentifier = { _ in "example.test" }
        dependencies.passesGatekeeper = { _ in false }
        dependencies.restore = { _, _ in throw RestoreError.expected }
        dependencies.helperIsEnabled = { false }
        dependencies.applyRollbackLedger = { _, _ in }
        var events: [Bool] = []
        let verdict = await CaskRollbackGuard.verify(
            token: cask.name,
            snapshotURL: URL(fileURLWithPath: "/tmp/example-snapshot.app"),
            validationURL: URL(fileURLWithPath: "/tmp/example-installation.app"),
            expecting: .init(teamID: "TEST", bundleIdentifier: "example.test", version: nil),
            dependencies: dependencies,
            onRollback: { token, active in
                #expect(token == cask.name)
                events.append(active)
            }
        )
        #expect(verdict == .rollbackFailed)
        #expect(events == [true, false])
    }

    @Test func stoppingCountsWaitingPackagesAsNotStarted() {
        let board = UpdateRunBoard(
            startedAt: .now, planned: [formula.key, cask.key, npm.key],
            rows: [cask.key: .installing, npm.key: .waiting],
            lanes: [.formulae: .waiting], items: [formula, cask, npm]
        )
        let activity = UpdateRunActivity(board: board, progress: nil, isStopping: true, isCheckingResult: false)
        #expect(activity.activeItems == [cask])
        #expect(activity.waitingCount == 0)
        #expect(activity.phase == .stopping)
        #expect(activity.notStartedCount == 2)
    }

    @Test func downloadNameIsShownOnlyWithAnAttributedDownloadInAFlyingBatch() {
        let board = UpdateRunBoard(startedAt: .now, planned: [formula.key, tool.key],
                                   lanes: [.formulae: .installing], items: [formula, tool])
        let unknown = UpgradeProgress(completedUnits: 0, totalUnits: 2, stage: .downloading(token: nil))
        let activity = UpdateRunActivity(board: board, progress: unknown, isStopping: false, isCheckingResult: false)
        #expect(activity.phase == .downloading)
        #expect(activity.knownDownloadToken == nil)
        let known = UpgradeProgress(completedUnits: 0, totalUnits: 2, stage: .downloading(token: "git"))
        let attributed = UpdateRunActivity(board: board, progress: known, isStopping: false, isCheckingResult: false)
        #expect(attributed.knownDownloadToken == "git")
    }
}
