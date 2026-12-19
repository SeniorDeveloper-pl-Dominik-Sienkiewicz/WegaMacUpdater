import SwiftUI
import MacUpdaterCore

struct GuidePresenter: ViewModifier {
    let attentionHeld: Bool
    @EnvironmentObject private var scan: ScanStore
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var session = GuideSession.shared
    @ObservedObject private var agent = MenuBarAgent.shared
    @AppStorage(SidebarSelection.storageKey) private var selection: SidebarSelection = .initial
    @State private var presented = false

    private var blocked: Bool {
        #if DEBUG
        // The layout probe drives Updates and Logs on a fresh profile without a user to dismiss a sheet.
        if ScanStore.layoutRegressionScenarioRequested { return true }
        #endif
        return attentionHeld || scan.hasStartupRecoveryNotice || scan.banner?.variant == .danger ||
            scan.updating || scan.undoBusy != nil || scan.manualBusy != nil ||
            scan.reservedReviewID != nil || !scan.heldForPasswordKeys.isEmpty
    }

    private var state: GuideScanState {
        GuideScanState(scan: scan, agentBusy: agent.checkInProgress)
    }

    func body(content: Content) -> some View {
        content
            .environment(\.wegaPortraitSuppressed, presented)
            .sheet(isPresented: $presented) {
                WegaGuideView(isScanning: state.busy, canScan: !blocked && state.canScan, scanProgress: state.progress, onSkip: {
                    close(.skipped)
                }, onFinish: {
                    close(.finished)
                }, onScan: {
                    guard session.acceptScan(canScan: !blocked && state.canScan) else { return }
                    presented = false
                    selection = .updates(.all)
                    scan.startCheck()
                    resumeSchedule()
                })
                .environment(\.wegaPortraitSuppressed, false)
                .wegaAppearance()
                .interactiveDismissDisabled()
            }
            .onChange(of: session.shouldPresent(active: phase == .active, blocked: blocked), initial: true) { _, show in
                if show { presented = true }
            }
            .onChange(of: blocked) { _, blocked in
                if blocked { presented = false }
            }
    }

    private func close(_ outcome: GuideSession.Outcome) {
        session.close(outcome)
        presented = false
        resumeSchedule()
    }

    private func resumeSchedule() {
        if session.defersLaunchScan { agent.start(afterGuide: true) }
    }
}

@MainActor
struct GuideScanState {
    let busy: Bool
    let canScan: Bool
    let progress: ScanBusyPresentation

    init(scan: ScanStore, agentBusy: Bool) {
        let windowBusy = scan.status == .checking || scan.isRefreshing
        busy = windowBusy || agentBusy
        canScan = !busy && scan.canStartCheck && scan.scanTask == nil
        progress = ScanBusyPresentation(progress: windowBusy ? scan.progress : nil)
    }
}
