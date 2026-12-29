import SwiftUI
import AppKit
import MacUpdaterCore

/// Jedna Wega R6 — what the menu-bar item opens: a 340 pt panel with the count, the last check,
/// up to five updates, „Sprawdź teraz”, „Otwórz Wegę”, the interval and the quit. It does the
/// same things the old menu did; „Otwórz Wegę”, a row and „Sprawdź teraz” then close it.
struct MenuBarPanel: View {
    @ObservedObject var agent: MenuBarAgent
    /// How many plugins have a newer version than the one installed; zero draws no row.
    var newerPlugins: Int = 0
    /// Opens the „Narzędzia AI” section in the window; the row calls it, then the panel closes.
    var openPlugins: () -> Void = {}
    /// UXP-17 — the check button names the background updates a check may start.
    @ObservedObject private var consents = BackgroundUpdateOptInStore.shared
    /// Redraws the day words at midnight, after a clock change and after sleep.
    @ObservedObject private var clock = DayClock.shared
    @Environment(\.openWindow) private var openWindow
    @State private var dismiss = MenuBarPanelDismiss()

    /// How many updates the panel names before „i jeszcze N w Wedze”; the full list is one click
    /// away through the list button.
    static let maxListedApps = 5

    /// „i jeszcze 3 w Wedze” under the listed rows, or nothing when every update is listed.
    static func overflowLine(total: Int) -> String? {
        guard total > maxListedApps else { return nil }
        return trf("i jeszcze %@ w Wedze", "\(total - maxListedApps)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if presentation().showsResults {
                updates
                actions
            } else {
                progress
            }
            shortcuts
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
            Image(nsImage: WegaHeadGlyph.menuBarImage)
                .resizable().scaledToFit().frame(width: 26, height: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(statusText)
                    .font(.wega(.body, weight: .semibold))
                if presentation().showsResults, let last = agent.lastCheck {
                    Text(lastResultLabel(last))
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                }
                if agent.windowRun == nil, let next = MenuBarMenuCopy.nextAttempt(
                    lastCheck: agent.scheduleAnchor, interval: agent.interval, isChecking: agent.checkInProgress, now: clock.now) {
                    Text(next)
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func lastResultLabel(_ last: Date) -> String {
        let checked = CheckedAtCopy.checked(at: last, now: clock.now)
        switch agent.latestOrigin {
        case .agent: return trf("Pasek menu · %@", checked)
        case .window: return trf("Okno Wegi · %@", checked)
        case nil: return trf("Zapisany wynik · %@", checked)
        }
    }

    @ViewBuilder private var progress: some View {
        if let run = agent.windowRun {
            ProgressView(value: Double(run.completedUnits), total: Double(max(1, run.totalUnits)))
                .accessibilityLabel(statusText)
            VStack(alignment: .leading, spacing: 8) {
                Button(run.stopLabel) { agent.stopWindowRun?() }
                    .buttonStyle(WegaSecondaryButtonStyle(labelLineLimit: 2))
                    .fixedSize(horizontal: false, vertical: true)
                    .disabled(!run.canStop)
                openButton
            }
        } else {
            ProgressView().progressViewStyle(.linear).accessibilityLabel(statusText)
            openButton
        }
    }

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
        }
        if agent.updateCount > 0 || !agent.outdatedEntries.isEmpty {
            Button {
                navigate(.updates(.all))
            } label: {
                Label(Self.overflowLine(total: agent.outdatedEntries.count) ?? tr("Pokaż wszystkie aktualizacje"),
                      systemImage: "list.bullet")
                    .font(.wega(.footnote))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
        }
        if newerPlugins > 0 { pluginsRow }
    }

    /// A card of its own under the updates: it opens the „Narzędzia AI” section, as the rows above
    /// open the window, and starts no check.
    private var pluginsRow: some View {
        WegaCard {
            Button {
                openPlugins()
                dismiss()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "puzzlepiece.extension")
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trp("%@ pluginów z nowszą wersją", newerPlugins))
                            .font(.wega(.body, weight: .semibold))
                        Text(tr("Narzędzia AI · Claude Code"))
                            .font(.wega(.footnote))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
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

    private var shortcuts: some View {
        HStack {
            shortcut(.history)
            Spacer()
            shortcut(.rollback)
            Spacer()
            shortcut(.schedule)
            Spacer()
            shortcut(.sources)
        }
    }

    private func shortcut(_ destination: SidebarSelection) -> some View {
        Button { navigate(destination) } label: {
            Label(destination.label, systemImage: destination.systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 26)
                .contentShape(Rectangle())
        }
        .help(destination.label)
        .buttonStyle(.borderless)
    }

    private func navigate(_ destination: SidebarSelection) {
        NotificationRouter.shared.route(to: destination)
        dismiss()
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Divider()
            HStack {
                Picker(tr("Sprawdzaj automatycznie"), selection: $agent.interval) {
                    ForEach(CheckInterval.allCases) { interval in
                        Text(interval.scheduleTitle).tag(interval)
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
        NotificationRouter.shared.route(to: .updates(.all), target: NotificationRouting.Target(key: entry.key))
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

    private var statusText: String { presentation().statusText }

    private func presentation() -> MenuBarStatusPresentation {
        MenuBarStatusPresentation(
            count: agent.updateCount, isChecking: agent.isChecking, failed: agent.lastCheckFailed,
            incomplete: agent.lastCheckIncomplete, lastCheck: agent.lastCheck, run: agent.windowRun,
            securityCount: agent.outdatedEntries.filter(\.possibleSecurityFix).count,
            windowScanning: agent.windowScanRunning, newerPlugins: newerPlugins
        )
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
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(entry.possibleSecurityFix ? Color.orange : Color.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.wega(.body, weight: .semibold))
                if let versions {
                    Text(versions).font(.wega(.footnote, monospaced: true)).foregroundStyle(.secondary)
                }
                if !detail.isEmpty { Text(detail).font(.wega(.footnote)) }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }
        .padding(.vertical, 5)
        .help(MenuBarMenuCopy.entryTitle(entry))
    }
}
