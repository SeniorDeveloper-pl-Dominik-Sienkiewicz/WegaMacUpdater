import SwiftUI
import MacUpdaterCore

struct UpdateReviewSheet: View {
    @ObservedObject var scan: ScanStore
    let review: UpdateReview
    let filter: UpdateFilter
    let onConfirm: () -> Void
    let onCancel: () -> Void
    @State private var assessments = [String: UpdateRisk]()
    @State private var showsCommands = false

    var body: some View {
        let current = scan.matchesReview(review, filter: filter)
        let casks = review.packageItems.filter { $0.kind == .cask }
        let labels = CaskDisplayName.labels(for: casks.map { ($0.name, review.paths[$0.name]) })
        let names = Dictionary(uniqueKeysWithValues: zip(casks.map(\.key), labels))
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Plan aktualizacji")).font(.wega(.title2, weight: .semibold))
            if current && !review.targets.isEmpty {
                Text(trp("Zaktualizować %@ pozycji?", review.targets.count)).font(.wega(.headline))
            }
            if !current {
                Label(tr("Dane zmieniły się. Przejrzyj plan ponownie."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.wegaCaramel)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if review.targets.isEmpty {
                        Text(tr("Nic nie zaznaczono"))
                    } else {
                        if current {
                            UpdateSimulationView(simulation: UpdateSimulation(
                                targets: review.targets, protection: review.protection,
                                downloads: review.downloads, risks: assessments
                            ))
                            UpdatePreflightPanel(review: review, sizes: scan.caskSizes)
                                .id(review.id)
                            UpdateReviewSummaryView(scan: scan, targets: review.targets,
                                                    replacements: review.replacements, filter: filter)
                        }
                        if current && casks.count + review.replacements.count > 1 {
                            Text(tr("Po próbie cofnięcia lub zmianie wydawcy wstrzymam kolejne aplikacje Homebrew. Rozpoczęte operacje dokończę."))
                                .font(.wega(.subheadline))
                        }
                        ForEach(review.targets) { item in
                            target(item, label: names[item.key], current: current)
                            Divider()
                        }
                        if !review.handoffs.isEmpty || !review.unresolved.isEmpty {
                            Label(tr("U producenta"), systemImage: "arrow.up.right.square")
                                .font(.wega(.headline))
                            Text((review.handoffs.map(\.name) + review.unresolved.map(\.name)).joined(separator: ", "))
                                .foregroundStyle(.secondary)
                        }
                        commands
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 8)
            }
            Divider()
            HStack {
                Button(tr("Anuluj"), action: onCancel).keyboardShortcut(.cancelAction)
                Spacer()
                if current {
                    Button(trf("Zaktualizuj wybrane (%@)", "\(review.targets.count)"), action: onConfirm)
                        .buttonStyle(WegaPrimaryButtonStyle())
                        .disabled(review.targets.isEmpty)
                } else {
                    Button(tr("Odśwież plan")) {
                        if scan.makeReview(for: filter, retry: review.retry) == nil { onCancel() }
                    }
                    .disabled(scan.updating || scan.isRefreshing || scan.status != .results || scan.manualBusy != nil || scan.undoBusy != nil)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 520, idealWidth: 660, minHeight: 360, idealHeight: 560)
        .onChange(of: review.id) { assessments.removeAll() }
        .task(id: current ? review.id : nil) {
            guard current else { return }
            await scan.probeDownloadSizes(targetKeys: review.keys)
        }
    }

    private func target(_ item: OutdatedItem, label: String?, current: Bool) -> some View {
        let replacement = review.replacements.first { $0.key == item.key }
        let path = replacement?.app.path ?? review.paths[item.name]
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title(item, label: label, replacement: replacement)).font(.wega(.headline))
                    VersionArrow(from: item.from ?? "—", to: item.to ?? "—", style: .full)
                }
                Spacer()
                ReviewActionButton(title: tr("Usuń z planu"), label: tr("Usuń z planu") + " " + item.name) {
                    _ = scan.removing(item.key, from: review, filter: filter)
                }
                .disabled(!current)
            }
            if current {
                Text(UpdateSimulationView.versionEvidence(item)).font(.wega(.footnote))
                Text(UpdateHealthCopy.impact(item.kind, protection: scan.caskProtection[item.name]))
                    .font(.wega(.footnote)).foregroundStyle(.secondary)
            }
            if item.kind == .cask {
                if let path, replacement == nil {
                    Text((path.path as NSString).abbreviatingWithTildeInPath)
                        .font(.wega(.caption)).textSelection(.enabled)
                }
                if current {
                    PlanPreviewCaskRow(token: item.name, download: review.downloads[item.name],
                                       protection: scan.caskProtection[item.name],
                                       mayNeedPassword: review.profiles[item.name]?.mayRequireAdminPassword ?? false,
                                       size: scan.caskSizes[item.name])
                    TrustPanel(path: path, caskChecksum: caskChecksumSignal(token: item.name, downloads: review.downloads),
                               caskToken: item.name, probeKey: item.key, rollback: scan.caskProtection[item.name],
                               onAssessment: { assessments[item.key] = $0 })
                        .id(review.id.uuidString + item.key)
                }
            }
        }
    }

    private func title(_ item: OutdatedItem, label: String?, replacement: QueuedCaskReplacement?) -> String {
        if let replacement {
            let path = (replacement.app.path.path as NSString).abbreviatingWithTildeInPath
            return replacement.ownsInstallation
                ? trf("Zaktualizuj %@ przez Homebrew (%@)", replacement.app.name, path)
                : trf("Zaktualizuj %@ i przekaż ją do Homebrew (%@)", replacement.app.name, path)
        }
        switch item.kind {
        case .formula: return "\(tr("Narzędzia Homebrew")) · \(item.name)"
        case .cask: return "Homebrew · \(label ?? item.name)"
        case .appStore: return "Mac App Store · \(item.name)"
        case .npm: return "npm · \(item.name)"
        }
    }

    private var commands: some View {
        WegaDisclosure(isExpanded: $showsCommands) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(scan.plannedCommands(targetKeys: review.keys).enumerated()), id: \.offset) { _, command in
                    Text("$ \(command.executable) \(command.arguments.joined(separator: " "))")
                        .font(.wega(.subheadline, monospaced: true))
                        .textSelection(.enabled)
                }
                if !review.replacements.isEmpty {
                    Text(tr("Wega dobierze instalację lub przeinstalowanie po sprawdzeniu wpisu Homebrew."))
                        .font(.wega(.subheadline))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(tr("Polecenia techniczne")).font(.wega(.headline))
        }
    }
}

struct ReviewActionButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    var label: String?
    let action: () -> Void

    var body: some View {
        let button = Button(title, action: action).accessibilityLabel(label ?? title)
        if NSApp.isFullKeyboardAccessEnabled {
            button
        } else {
            button
                .focusable(isEnabled)
                .onKeyPress(.space) {
                    guard isEnabled else { return .ignored }
                    action()
                    return .handled
                }
        }
    }
}
