import SwiftUI
import MacUpdaterCore

struct SourceStatusView: View {
    @EnvironmentObject private var scan: ScanStore
    @ObservedObject private var clock = DayClock.shared
    @ObservedObject var agent: MenuBarAgent = .shared
    let onNavigate: (SidebarSelection) -> Void
    @State private var collapsed = false

    private var published: MenuBarScanResult? {
        let result = agent.lastResult
        return SourceStatus.prefersPublishedResult(result?.scannedAt, over: scan.lastCheck) ? result : nil
    }

    private var reports: ScanSourceReports { published?.sources ?? scan.sourceReports }

    private var needsAttention: Bool {
        let complete = published.map { $0.failedChecks == 0 } ?? scan.lastScanComplete
        return SourceStatus.needsAttention(reports, scanComplete: complete)
    }

    private var stamp: String {
        guard let date = published?.scannedAt ?? scan.lastCheck else { return tr("Jeszcze nie sprawdzano") }
        let time = CheckedAtCopy.day(date, now: clock.now)
        guard published != nil else { return trf("Zapisany wynik · %@", time) }
        switch agent.latestOrigin {
        case .agent: return trf("Pasek menu · %@", time)
        case .window: return trf("Okno Wegi · %@", time)
        case nil: return trf("Zapisany wynik · %@", time)
        }
    }

    private var canStart: Bool {
        scan.canStartCheck && scan.manualBusy == nil && scan.reservedReviewID == nil && !agent.checkInProgress
    }

    var body: some View {
        VStack(spacing: WegaLayout.sectionSpacing) {
            ToolMiniBand(title: tr("Stan źródeł"), summary: agent.checkInProgress ? tr("Sprawdzam…") : stamp,
                         action: ToolMiniBandAction(title: tr("Uruchom pełny skan")) {
                             if canStart { scan.startCheck() }
                         },
                         state: agent.checkInProgress ? .scanning(progress: nil) : needsAttention ? .failed : .calm,
                         isCollapsed: collapsed)
                .disabled(!canStart)
            ScrollView {
                VStack(spacing: WegaLayout.sectionSpacing) {
                    results
                    WegaCard {
                        HStack {
                            LabeledContent(tr("Sprawdzaj automatycznie"), value: agent.interval.scheduleTitle)
                            Button(tr("Harmonogram")) { onNavigate(.schedule) }
                        }
                        .padding(14)
                    }
                }
            }
        }
        .padding(WegaLayout.listGutter)
        .onGeometryChange(for: Bool.self) { ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height) } action: { collapsed = $0 }
        .wegaAttention(needsAttention)
    }

    private var results: some View {
        WegaCard {
            WegaCardHeader(icon: "antenna.radiowaves.left.and.right", title: tr("Źródła"), caption: stamp) {
                if needsAttention {
                    Button(tr("Logi")) { onNavigate(.logs) }
                }
            }
            VStack(spacing: 12) {
                if needsAttention && reports.all.isEmpty {
                    Text(tr("Nie udało się sprawdzić aktualizacji")).foregroundStyle(Color.wegaDanger)
                }
                ForEach(SourceCommunication.coverageNotes(reports), id: \.self) { note in
                    Text(note).font(.wega(.callout)).frame(maxWidth: .infinity, alignment: .leading)
                }
                row(SourceCommunication.readyName(.homebrew), .list(reports.brew, count: published == nil ? scan.brewOutdated?.totalCount : published?.brew?.totalCount))
                Divider()
                row(tr("Katalog Homebrew"), .catalog(in: reports))
                if reports.brewMetadata?.didFail == true {
                    Text(tr("Nie udało mi się odświeżyć katalogu. Wynik Homebrew może być nieaktualny."))
                        .font(.wega(.callout))
                        .foregroundStyle(Color.wegaDanger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                row("Mac App Store (mas)", .list(reports.mas, count: published?.mas.count ?? scan.masOutdated.count))
                Divider()
                row(SourceCommunication.readyName(.npm), .list(reports.npm, count: published?.npm.count ?? scan.npmOutdated.count))
                Divider()
                row(tr("Producenci"), .list(reports.manual, count: published?.manualApps.count ?? scan.manualOutdated.count))
                Text(tr("Liczby pokazują wyniki źródeł przed zastosowaniem reguł."))
                    .font(.wega(.caption))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
        }
    }

    private func row(_ title: String, _ status: SourceStatus) -> some View {
        LabeledContent {
            Text(description(status))
                .foregroundStyle(status == .failed ? Color.wegaDanger : Color.secondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        } label: {
            Text(title).font(.wega(.body, weight: .medium))
        }
        .accessibilityElement(children: .combine)
    }

    private func description(_ status: SourceStatus) -> String {
        switch status {
        case .unknown: tr("Brak raportu z kontroli")
        case .skipped: tr("Pominięto odświeżanie katalogu")
        case .missingTool: tr("Brak narzędzia")
        case .failed: tr("Błąd kontroli · sprawdź logi")
        case .refreshed: tr("Katalog odświeżony")
        case .answered(0): tr("Źródło nie zgłosiło aktualizacji")
        case .answered(let count): trf("Aktualizacje: %@", String(count))
        }
    }
}
