import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Startup recovery presentation") @MainActor
struct StartupRecoveryPresentationTests {
    @Test func launchAndManualScanWaitForRecovery() async {
        let scan = ScanStore(startupRecoveryPending: true)
        #expect(!scan.canStartCheck)
        scan.startLaunchRefresh()
        scan.startCheck()
        #expect(scan.scanTask == nil)
        scan.finishStartupRecovery(.init())
        #expect(scan.scanTask != nil)
        await scan.scanTask?.value
        scan.startLaunchRefresh()
        #expect(scan.scanTask == nil)
    }

    @Test func recoveringAnInterruptedRunTakesPriorityOverLaterSuccessAndIsPresentedOnce() {
        let scan = ScanStore(startupRecoveryPending: true)
        let success = BannerData(variant: .success, title: "Success", message: "Finished")
        scan.showBanner(success)
        let report = UpdateOperationRecovery.Report(
            abortedTokens: ["skipped"], committedTokens: ["verified"],
            rolledBackTokens: ["restored"], unrecoverableTokens: ["failed"]
        )

        scan.finishStartupRecovery(report)
        let recoveryBanner = scan.banner
        #expect(recoveryBanner?.variant == .danger)
        #expect(recoveryBanner?.action == .openLogs)
        #expect(recoveryBanner?.message.contains("skipped") == true)
        #expect(recoveryBanner?.message.contains("verified") == true)
        #expect(recoveryBanner?.message.contains("restored") == true)
        #expect(recoveryBanner?.message.contains("failed") == true)
        #expect(scan.canStartCheck)
        #expect(scan.hasStartupRecoveryNotice)

        scan.showBanner(success)
        scan.finishStartupRecovery(report)
        #expect(scan.banner == recoveryBanner)
        scan.dismissBanner()
        #expect(scan.banner == success)
        #expect(!scan.hasStartupRecoveryNotice)
    }

    @Test func cleanLaunchDoesNotClaimRecoveredUpdates() {
        let scan = ScanStore(startupRecoveryPending: true)
        scan.finishStartupRecovery(.init())
        #expect(scan.canStartCheck)
        #expect(scan.banner == nil)
    }
}
