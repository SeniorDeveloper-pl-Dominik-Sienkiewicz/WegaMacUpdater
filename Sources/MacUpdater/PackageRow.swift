import SwiftUI
import MacUpdaterCore

// MARK: - PackageRow

struct PackageRow: View {
    @Environment(\.updateColumns) private var columns
    let name: String
    var token: String?          = nil
    var iconPath: URL?          = nil
    var currentVersion: String? = nil
    var latestVersion: String?  = nil
    var isSelected: Bool        = false
    var isInspected: Bool       = false
    var securityFix: Bool       = false
    var requiresForce: Bool     = false
    /// M5 — whether snapshot → canary → auto-rollback covers this upgrade. `nil` where the
    /// question does not apply (formulae, npm, App Store), so the row stays silent rather
    /// than implying a verdict it does not have.
    var rollback: RollbackProtection.Verdict? = nil
    /// UX-18 — the row's source, shown when its card mixes sources (grouping by urgency).
    var source: String? = nil
    /// UX-18 — why the rollback net cannot cover this row, for sources that keep no previous
    /// version. Shown as a muted shield on the row when its card has no per-source caption.
    var rollbackUnavailableReason: String? = nil
    /// C2 §4.6 — where the running update has got to for this row; `nil` outside a run and for
    /// rows whose batch speaks on the group header.
    var runStatus: UpdateRunRowStatus? = nil
    var runIsStopping = false
    var onToggle: (@MainActor @Sendable () -> Void)? = nil
    var onSelect: (() -> Void)? = nil
    /// M5 — the ignore / pin actions, previously reachable only by right-click.
    var onRules: (() -> Void)? = nil
    var onIgnore: (() -> Void)? = nil
    var onPin:    (() -> Void)? = nil
    /// UX-12 — skip just the version on offer; a later release surfaces again.
    var onSkip:   (() -> Void)? = nil
    /// F3 — per-app opt-in for unattended background upgrades. Offered only where the
    /// rollback net covers the cask, so the menu never proposes what Wega cannot undo.
    var backgroundUpdateToken: String? = nil
    /// UXP-21 — whether this row is its group's one Tab stop; the others are reached by arrow.
    var isTabStop = true
    /// UXP-21 — moves focus to the neighbouring row; `false` at the group's edge.
    var onMove: ((RowMoveDirection) -> Bool)? = nil

    @Environment(\.isEnabled) private var isEnabled
    /// Space on a focused ⋯ opens its menu; reaching the row, it would queue the update.
    @FocusState private var menuFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            UpdateTableColumns(spansVersions: runStatus != nil) {
                if let onToggle {
                    Toggle(isOn: selectionToggleBinding(isOn: isSelected, toggle: onToggle)) { EmptyView() }
                        .toggleStyle(WegaQueueToggleStyle())
                        .accessibilityLabel(trf("Kolejka: %@", name))
                        .focusable(false)
                } else {
                    QueueHandoffMark()
                }
            } identity: {
                HStack(spacing: 6) {
                    if let path = iconPath {
                        AppIcon(path: path, size: WegaLayout.updateIconSize)
                    } else {
                        PackageLetterIcon(name: name, size: WegaLayout.updateIconSize)
                    }
                    identity
                }
            } installed: {
                UpdateTableVersion(version: currentVersion)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(runStatus == nil ? 1 : 0)
                    .overlay(alignment: .leading) {
                        if let runStatus {
                            UpdateRunStatusChip(status: runStatus, isStopping: runIsStopping)
                                .accessibilityHidden(true)
                        }
                    }
            } available: {
                UpdateTableVersion(version: latestVersion, previous: currentVersion, emphasis: emphasis)
                    .opacity(runStatus == nil ? 1 : 0)
            } source: {
                Text(source ?? "—")
                    .font(.wega(.caption))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(source ?? "—")
            } rollback: {
                rollbackCell
            } menu: {
                if onSelect != nil || onToggle != nil || onIgnore != nil || onPin != nil || onSkip != nil {
                    Menu {
                        rowActions
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.wega(.callout))
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                    .focusable(isTabStop)
                    .focused($menuFocused)
                    .accessibilityLabel(trf("Więcej działań dla %@", name))
                }
            }
        }
        .padding(.horizontal, WegaLayout.cardPadding)
        .padding(.vertical, columns.padding)
        .queueRowSelection(isInspected)
        .contentShape(Rectangle())
        .onTapGesture { onSelect?() }
        .focusable(onSelect != nil && isTabStop)
        // A row focused before a run or a scan disabled the list keeps its focus; it answers nothing.
        .onKeyPress(.return) {
            guard isEnabled else { return .ignored }
            return PackageRowKeyboardBehavior.handle(
                .inspect,
                onSelect: onSelect,
                onToggle: onToggle
            ) ? .handled : .ignored
        }
        .onKeyPress(.space) {
            guard isEnabled else { return .ignored }
            guard !menuFocused else { return .ignored }
            return PackageRowKeyboardBehavior.handle(
                .toggleSelection,
                onSelect: onSelect,
                onToggle: onToggle
            ) ? .handled : .ignored
        }
        .onKeyPress(.upArrow) { onMove?(.up) == true ? .handled : .ignored }
        .onKeyPress(.downArrow) { onMove?(.down) == true ? .handled : .ignored }
        .contextMenu { if isEnabled { rowActions } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(PackageRowAccessibility.label(name: name, token: shownToken, from: currentVersion, to: latestVersion,
                                                          source: source, rollback: rollback,
                                                          rollbackUnavailable: rollbackUnavailableReason != nil,
                                                          run: runStatus.map { $0.title(isStopping: runIsStopping) }, isQueued: isSelected))
        .accessibilityHint(PackageRowAccessibility.hint(isQueued: isSelected))
        .accessibilityActions {
            if isEnabled {
                if let onSelect { Button(tr("Pokaż szczegóły"), action: onSelect) }
                if let onRules { Button(tr("Reguły aktualizacji"), action: onRules) }
                if let onIgnore { Button(tr("Nie aktualizuj"), action: onIgnore) }
                if let onSkip { Button(tr("Pomiń tę wersję"), action: onSkip) }
            }
        }
    }

    /// The token line under the name, only when the token says something the name does not.
    private var shownToken: String? {
        token == name ? nil : token
    }

    @ViewBuilder
    private var rowActions: some View {
        if let onSelect {
            Button(action: onSelect) { Label(tr("Pokaż szczegóły"), systemImage: "info.circle") }
        }
        if let onToggle {
            Button(action: onToggle) {
                Label(tr(isSelected ? "Usuń z kolejki" : "Dodaj do kolejki"),
                      systemImage: isSelected ? "minus.circle" : "plus.circle")
            }
        }
        if let onRules {
            Button(action: onRules) { Label(tr("Reguły aktualizacji"), systemImage: "slider.horizontal.3") }
        }
        if let onIgnore {
            Button(action: onIgnore) { Label(tr("Nie aktualizuj"), systemImage: "bell.slash") }
        }
        if let onSkip {
            Button(action: onSkip) { Label(tr("Pomiń tę wersję"), systemImage: "forward.end") }
        }
        if let onPin {
            Button(action: onPin) { Label(tr("Przypnij wersję…"), systemImage: "pin") }
        }
        if let token = backgroundUpdateToken, rollback == .protected {
            Divider()
            BackgroundUpdateToggle(token: token)
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).fontWeight(.semibold)
                .lineLimit(2)
                .help(name)
            if let token = shownToken {
                Text(token)
                    .font(.wega(.caption, monospaced: true))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(token)
            }
            if rollback == .protected {
                RollbackScopeNotice(scope: RollbackProtection.scope(token: token ?? name), compact: true)
            }

        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emphasis: VersionEmphasisKind {
        versionEmphasis(changeKind: versionChangeKind(from: currentVersion ?? "", to: latestVersion ?? ""),
                        isSecurityFix: securityFix, requiresForce: requiresForce)
    }

    @ViewBuilder
    private var rollbackCell: some View {
        if let rollback {
            RollbackBadge(verdict: rollback, scope: RollbackProtection.scope(token: token ?? name))
        } else if let rollbackUnavailableReason {
            Image(systemName: "shield.slash")
                .font(.wega(.callout))
                .foregroundStyle(.secondary)
                .help(rollbackUnavailableReason)
                .accessibilityLabel(rollbackUnavailableReason)
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }

}

// MARK: - Rollback badge (M5)

/// Describes app-bundle rollback capability without implying Docker environment recovery.
private struct RollbackBadge: View {
    let verdict: RollbackProtection.Verdict
    let scope: RollbackProtection.Scope

    var body: some View {
        switch verdict {
        case .protected:
            Image(systemName: "shield.lefthalf.filled")
                .font(.wega(.callout))
                .foregroundStyle(Color.wegaSuccess)
                .help(RollbackScopePresentation.notice(for: scope)?.localizedDescription
                      ?? tr("Przed aktualizacją robię kopię. Jeśli nowa wersja nie przejdzie testu, wracam do poprzedniej."))
                .accessibilityLabel(tr(RollbackScopePresentation.notice(for: scope)?.title ?? "Chronione automatycznym cofnięciem"))
        case .unprotected:
            Image(systemName: "shield.slash")
                .font(.wega(.callout))
                .foregroundStyle(.tertiary)
                .help(tr("Ten cask nie instaluje aplikacji, więc nie da się zrobić kopii ani cofnąć aktualizacji."))
                .accessibilityLabel(tr("Bez ochrony cofnięciem"))
        }
    }
}
