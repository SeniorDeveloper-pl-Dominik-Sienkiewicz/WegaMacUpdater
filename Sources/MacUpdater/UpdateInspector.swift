import SwiftUI
import MacUpdaterCore

private struct PanelText: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder func body(content: Content) -> some View {
        if scheme == .dark {
            content.foregroundStyle(Color.white, Color.white.opacity(0.78), Color.white.opacity(0.64))
        } else {
            content
        }
    }
}

extension View {
    func wegaPanelText() -> some View { modifier(PanelText()) }
}

struct UpdateInspector: View {
    @ObservedObject var scan: ScanStore
    let filter: UpdateFilter
    @Binding var queue: Bool
    @EnvironmentObject private var policies: UpdatePolicyStore
    @Environment(\.selectedRule) private var selectedRule

    var body: some View {
        switch scan.inspectorMode(queue: queue) {
        case .application:
            InspectorPane(
                update: scan.inspectedUpdate, busyToken: scan.manualBusy,
                onInstall: { token in Task { await scan.installManual(token: token) } },
                caskDownloads: scan.caskDownloads, caskProtection: scan.caskProtection,
                caskProtectionResolved: scan.caskProtectionResolved,
                queueableReplacements: scan.queueableCaskReplacements(for: .all),
                rules: policies.policiesMap, onOpenRules: {
                    if let update = scan.inspectedUpdate { selectedRule?.wrappedValue = RuleSubject(update) }
                }
            )
        case .queue:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Button { queue = false } label: {
                        Label(tr("Wróć do szczegółów"), systemImage: "chevron.left")
                    }.buttonStyle(.link)
                    Text(tr("Kolejka aktualizacji")).font(.wega(.title2, weight: .semibold))
                    let targets = scan.updateTargets(for: filter)
                    if targets.isEmpty {
                        Text(tr("Nic nie zaznaczono"))
                    }
                    ForEach(targets) { item in
                        Button {
                            queue = false
                            scan.inspectedKey = item.key
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name).font(.wega(.headline))
                                VersionArrow(from: item.from ?? "—", to: item.to ?? "—", style: .full)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }
                .padding(16)
            }.wegaPanelText()
        case .working:
            VStack(spacing: 12) {
                ProgressView()
                Text(scan.updating ? tr("Aktualizuję wybrane pakiety") : tr("Sprawdzam aktualizacje…"))
                if let progress = scan.upgradeProgress {
                    Text("\(progress.completedUnits) / \(progress.totalUnits)").monospacedDigit()
                }
            }.wegaPanelText()
        case .overview, .error:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("Aktualizacje")).font(.wega(.title2, weight: .semibold))
                    if let error = scan.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle")
                    }
                    if let report = scan.runReport, report.holdsAttention {
                        Text(report.statusTitle).font(.wega(.headline))
                        Text(report.namesNeedingAttention.joined(separator: ", "))
                    }
                    if scan.status == .ready {
                        Text(tr("Sprawdź aktualizacje"))
                        Text(SourceCommunication.readyMessage(for: ScanSource.allCases))
                    } else {
                        Text(scan.lastScanComplete ? tr("Skan pełny") : tr("Skan niepełny"))
                        UpdateSourceDetails(timestamp: scan.lastCheck.map { CheckedAtCopy.checked(at: $0, now: Date()) },
                                            catalogNote: nil, reports: scan.sourceReports)
                    }
                    Text(tr("Wybierz aktualizację, aby zobaczyć szczegóły")).foregroundStyle(.secondary)
                }.padding(16)
            }.wegaPanelText()
        }
    }
}
