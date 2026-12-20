import SwiftUI
import MacUpdaterCore

struct InventoryInspector: View {
    @State private var showsHistory = false
    @EnvironmentObject private var inventory: InventoryStore
    @EnvironmentObject private var scan: ScanStore
    @EnvironmentObject private var policies: UpdatePolicyStore
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var menuBar = MenuBarAgent.shared
    let session: InventorySession
    let onUpdate: (String) -> Void
    let onRule: (RuleSubject) -> Void
    let onReview: (URL) -> Void

    var body: some View {
        if let app = session.resolve(in: inventory.apps) {
            ViewThatFits(in: .vertical) {
                details(app).fixedSize(horizontal: false, vertical: true)
                ScrollView { details(app) }
            }
        } else {
            ContentUnavailableView(tr("Wybierz aplikację ze spisu"), systemImage: "square.grid.2x2")
        }
    }

    private func details(_ app: ApplicationInfo) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            let checks = InventoryCheckSource.checksByPath(scan: scan.installationChecks, scanCheckedAt: scan.lastCheck,
                                                          background: menuBar.lastResult)
            InventoryInspectorSummary(app: app, check: checks[app.installation], policies: policies.policiesMap,
                                      activity: inventory.activity[app.installation])
            if !inventory.isScanning, let measurement = inventory.footprintMeasurement, measurement.readAt == inventory.lastReadAt {
                InventoryFootprintCell(footprint: measurement.sizes[app.installation],
                                       change: measurement.changes[app.installation], showingGrowth: true)
                if let upgrade = measurement.upgrades[app.installation] {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Rozmiar aplikacji przy zmianie wersji")).font(.wega(.subheadline, weight: .semibold))
                        LabeledContent(upgrade.previous, value: ByteCountFormatter.string(fromByteCount: upgrade.before, countStyle: .file))
                        LabeledContent(upgrade.current, value: ByteCountFormatter.string(fromByteCount: upgrade.after, countStyle: .file))
                        LabeledContent(tr("Różnica rozmiaru pakietu"), value: ByteCountFormatter.string(fromByteCount: upgrade.delta, countStyle: .file))
                    }
                    .font(.wega(.footnote))
                }
                if let samples = measurement.history[app.installation], samples.count > 1 {
                    WegaDisclosure(isExpanded: $showsHistory) {
                        ForEach(Array(samples.reversed()), id: \.date) { sample in
                            LabeledContent(sample.date.formatted(date: .abbreviated, time: .shortened),
                                           value: ByteCountFormatter.string(fromByteCount: sample.bytes, countStyle: .file))
                        }
                    } label: {
                        Text(tr("Historia rozmiaru"))
                    }
                    .font(.wega(.footnote))
                }
            }
            Divider()
            if let key = InventoryDestination.key(for: app, scan: scan) {
                Button(tr("Pokaż aktualizację")) { onUpdate(key) }
                    .buttonStyle(WegaPrimaryButtonStyle())
            }
            if let subject = InventoryDestination.rule(for: app, scan: scan) {
                Button(tr("Reguły aktualizacji")) { onRule(subject) }
            }
            Button(tr("Katalogi skanowania")) { SettingsRoute.shared.open(.scanDirectories, with: openSettings) }
            if let path = inventory.activity[app.installation]?.uninstallReviewTarget(for: app) {
                Button(tr("Przejrzyj odinstalowanie")) { onReview(path) }
            }
        }
        .buttonStyle(WegaSecondaryButtonStyle())
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InventoryInspectorSummary: View {
    let app: ApplicationInfo
    let check: InstallationCheck?
    let policies: [String: UpdatePolicy]
    let activity: InventoryAppActivity?

    var body: some View {
        let state = InventoryCheckPresentation(app: app, check: check, policies: policies)
        VStack(alignment: .leading, spacing: 10) {
            Label(app.name, systemImage: "app").font(.wega(.headline))
            Text(app.path.path).font(.wega(.caption)).textSelection(.enabled).foregroundStyle(.secondary)
            LabeledContent(tr("Wersja"), value: app.version ?? "—")
            LabeledContent(tr("Źródło"), value: app.isManagedByBrew ? "Homebrew" : app.isManagedByMas ? "App Store" : tr("Ręcznie"))
            Divider()
            Text(state.title).font(.wega(.headline))
            if CheckAge(lastSuccess: state.check?.lastSuccessfulCheck, now: .now) == .overdue {
                Label(tr("Ostatnia pełna kontrola co najmniej 30 dni temu. Ponów skan."), systemImage: "clock")
            }
            Text(state.evidenceSummary)
            if let note = state.conflictNote { Label(note, systemImage: "exclamationmark.triangle") }
            if let explanation = state.explanation { Text(explanation) }
            ForEach(Array((state.check?.sources ?? []).enumerated()), id: \.offset) { _, source in
                Text(state.sourceDetail(source)).font(.wega(.caption))
            }
            if let date = state.check?.checkedAt {
                Text(CheckedAtCopy.checked(at: date, now: .now))
            }
            Text(activity?.lastOpenedAt.map { trf("Otwarto %@", $0.formatted(date: .numeric, time: .omitted)) }
                ?? tr("Brak danych o otwarciu"))
        }
    }
}
