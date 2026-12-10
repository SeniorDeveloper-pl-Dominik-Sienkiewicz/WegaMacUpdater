import SwiftUI
import AppKit
import MacUpdaterCore

/// Jedna Wega R6 — what the menu-bar item opens: a 340 pt panel with the count, the last check,
/// up to five updates, „Sprawdź teraz”, „Otwórz Wegę”, the interval and the quit. It does the
/// same things the old menu did; „Otwórz Wegę”, a row and „Sprawdź teraz” then close it.
struct MenuBarPanel: View {
    @ObservedObject var agent: MenuBarAgent
    /// UXP-17 — the check button names the background updates a check may start.
    @ObservedObject private var consents = BackgroundUpdateOptInStore.shared
    /// Redraws the day words at midnight, after a clock change and after sleep.
    @ObservedObject private var clock = DayClock.shared
    @Environment(\.openWindow) private var openWindow
    @State private var dismiss = MenuBarPanelDismiss()

    /// How many updates the panel names before „i jeszcze N w Wedze”; the full list is one click
    /// away behind „Otwórz Wegę”.
    static let maxListedApps = 5

    /// „i jeszcze 3 w Wedze” under the listed rows, or nothing when every update is listed.
    static func overflowLine(total: Int) -> String? {
        guard total > maxListedApps else { return nil }
        return trf("i jeszcze %@ w Wedze", "\(total - maxListedApps)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let run = agent.windowRun {
                Button(run.stopLabel) { agent.stopWindowRun?() }
                    .buttonStyle(WegaSecondaryButtonStyle())
                    // The Polish „stopping” label is a few points wider than the panel.
                    .minimumScaleFactor(0.85)
                    .disabled(!run.canStop)
            }
            updates
            actions
            footer
        }
        .padding(12)
        .frame(width: WegaLayout.menuBarPanelWidth, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor),
                    in: RoundedRectangle(cornerRadius: WegaLayout.menuBarPanelRadius, style: .continuous))
        .background(MenuBarPanelWindowReader(dismiss: dismiss))
    }

    /// The head, the one-line status, the last-check time and, when checks are scheduled, the
    /// next attempt — which needs Wega running.
    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            WegaHead(size: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(statusText)
                    .font(.wega(.body, weight: .semibold))
                if let last = agent.lastCheck {
                    Text(CheckedAtCopy.checked(at: last, now: clock.now))
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                }
                if let next = MenuBarMenuCopy.nextAttempt(
                    lastCheck: agent.lastCheck, interval: agent.interval, isChecking: agent.checkInProgress, now: clock.now) {
                    Text(next)
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The names come from the last check under the same ignore and pin rules as the badge, so
    /// the list can never disagree with the count above it. Each row opens its update in the window.
    @ViewBuilder private var updates: some View {
        if !agent.outdatedEntries.isEmpty {
            WegaCard {
                ForEach(agent.outdatedEntries.prefix(Self.maxListedApps), id: \.key) { entry in
                    if entry.key != agent.outdatedEntries.first?.key { Divider() }
                    Button { reveal(entry) } label: { MenuBarPanelRow(entry: entry).contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(MenuBarMenuCopy.entryTitle(entry))
                }
                .padding(.horizontal, 6)
            }
            if let overflow = Self.overflowLine(total: agent.outdatedEntries.count) {
                Text(overflow)
                    .font(.wega(.footnote))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// Side by side when both fit, stacked when the consent-aware check title is long.
    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { checkButton; openButton }
            VStack(alignment: .leading, spacing: 8) { checkButton; openButton }
        }
    }

    private var checkButton: some View {
        Button(MenuBarMenuCopy.checkTitle(isChecking: agent.checkInProgress, consentCount: consents.consents.count)) {
            Task { await agent.checkNow() }
            dismiss()
        }
        .buttonStyle(WegaPrimaryButtonStyle())
        .disabled(agent.checkInProgress)
    }

    private var openButton: some View {
        Button(tr("Otwórz Wegę")) {
            // Activate first: while the app is hidden its window counts as closed.
            NSApplication.shared.activate(ignoringOtherApps: true)
            NotificationRouter.shared.showMainWindow(opening: { openWindow(id: "main") })
            dismiss()
        }
        .buttonStyle(WegaSecondaryButtonStyle())
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Divider()
            HStack {
                Picker(tr("Sprawdzaj automatycznie"), selection: $agent.interval) {
                    ForEach(CheckInterval.allCases) { interval in
                        Text(intervalLabel(interval)).tag(interval)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 8)
                Button(tr("Zakończ Wegę")) {
                    requestQuit()
                }
                .buttonStyle(.borderless)
            }
            .font(.wega(.footnote))
        }
    }

    /// Opens the window on all updates with this row in the inspector. Activate first, as
    /// „Otwórz Wegę” does: while the app is hidden its window counts as closed.
    private func reveal(_ entry: MenuBarOutdatedEntry) {
        NSApplication.shared.activate(ignoringOtherApps: true)
        NotificationRouter.shared.route(to: .updates(.all))
        agent.revealInWindow?(entry.key)
        dismiss()
    }

    /// REL-06 — this used to be a bare `terminate(nil)`, which killed a running `brew
    /// upgrade --cask` from a menu click. The decision now belongs to one place,
    /// `AppDelegate.applicationShouldTerminate`, which `terminate(_:)` runs: keeping a
    /// second copy of the policy here is how the two would drift apart.
    ///
    /// What the panel still has to do itself is check `MutationGuard.shared.isMutating`
    /// (which reads `UpgradeMutex.isBusy` among others): the confirmation is a *window*,
    /// and the menu-bar extra is not a regular app activation — without bringing Wega
    /// forward the alert opens behind whatever the user was looking at and the click
    /// merely seems to have done nothing.
    private func requestQuit() {
        if MutationGuard.shared.isMutating {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        NSApplication.shared.terminate(nil)
    }

    private var statusText: String {
        MenuBarStatusPresentation(
            count: agent.updateCount, isChecking: agent.isChecking, failed: agent.lastCheckFailed,
            incomplete: agent.lastCheckIncomplete, lastCheck: agent.lastCheck, run: agent.windowRun,
            securityCount: agent.outdatedEntries.filter(\.possibleSecurityFix).count,
            windowScanning: agent.windowScanRunning
        ).statusText
    }

    private func intervalLabel(_ interval: CheckInterval) -> String {
        switch interval {
        case .off:         return tr("Wyłączone")
        case .hourly:      return tr("Co godzinę")
        case .every6Hours: return tr("Co 6 godzin")
        case .daily:       return tr("Codziennie")
        }
    }
}

/// One update in the panel: the name, the security marker when the notes may describe a fix,
/// and the version arrow. No source: `MenuBarOutdatedEntry` carries none.
struct MenuBarPanelRow: View {
    let entry: MenuBarOutdatedEntry

    var icon: String { entry.possibleSecurityFix ? "shield.lefthalf.filled" : "app" }

    var detail: String { entry.possibleSecurityFix ? "⚠︎ " + tr("możliwa poprawka bezpieczeństwa") : "" }

    /// „4.47 → 4.48”, or „→ 6.0” when only the new version is known.
    var versions: String? {
        guard let to = entry.to else { return nil }
        guard let from = entry.from else { return "→ \(to)" }
        return "\(from) → \(to)"
    }

    var body: some View {
        WegaFamilyRow(icon: icon, title: entry.name, detail: detail, value: versions)
    }
}
