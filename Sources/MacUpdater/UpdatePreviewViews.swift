#if DEBUG
import SwiftUI
import MacUpdaterCore

/// The update column for Xcode previews and deterministic screenshot capture.
/// The application shell can mount it without creating any of the live stores.
struct UpdatePreviewWindow: View {
    let scenario: UpdatePreviewScenario
    @State private var table = UpdateTableState()

    var body: some View {
        let fixture = scenario.fixture
        VStack(spacing: WegaLayout.sectionSpacing) {
            if scenario == .firstScan {
                ScanProgressScene(progress: fixture.scan?.progress,
                                  accessory: ScanRoundButton(state: .cancel, onStart: {}, onCancel: {}))
            } else {
                UpdatePreviewBand(fixture: fixture)
                if fixture.report == nil && !fixture.entries.isEmpty {
                    let cli = fixture.packages.filter { $0.kind == .formula || $0.kind == .npm }.count
                    UpdateScopeBar(filter: .all,
                                   counts: .init(apps: fixture.entries.count - cli, cli: cli, security: 0, attention: fixture.manual.count),
                                   onChange: { _ in })
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if fixture.report == nil && !fixture.entries.isEmpty {
                    UpdateTableHeader(column: table.column, ascending: table.ascending) { table.sort(by: $0) }
                        .disabled(fixture.isChecking)
                }
                if fixture.hiddenCount > 0 {
                    HiddenByRulesRow(count: fixture.hiddenCount, onShow: {})
                }
                if let report = fixture.report {
                    UpdatePreviewReportRows(report: report)
                } else {
                    UpdatePreviewList(fixture: fixture, table: table)
                }
                UpdateResultsQueue(presentation: fixture.band, allowsRun: !fixture.selected.isEmpty && !fixture.isChecking && fixture.report == nil,
                                   allowsPlan: !fixture.isChecking && fixture.report == nil, help: "", onShowPlan: {}, onRun: {}, onShowQueue: {})
            }
        }
        .padding(WegaLayout.listGutter)
        .transaction { $0.disablesAnimations = true }
    }
}

private struct UpdatePreviewBand: View {
    let fixture: UpdatePreviewFixture

    var body: some View {
        var band = fixture.band
        band.hiddenCount = fixture.hiddenCount
        return Group {
            if fixture.scan != nil || fixture.summary != nil {
                UpdateBand(presentation: band, scan: fixture.scan, planLinkEnabled: false, onShowPlan: {},
                           summary: fixture.summary, action: { _ in EmptyView() })
            } else {
                UpdateResultsHeader(presentation: band, sourceReports: previewReports,
                                    scanButton: ScanRoundButton(state: .start(enabled: true), onStart: {}, onCancel: {}))
            }
        }
    }

    private var previewReports: ScanSourceReports {
        let successful = ScanSourceReport(outcome: .succeeded)
        return ScanSourceReports(brewMetadata: successful, brew: successful, mas: successful,
                                 npm: fixture.incomplete ? .init(outcome: .failed("npm")) : successful, manual: successful)
    }

}

private struct UpdatePreviewList: View {
    let fixture: UpdatePreviewFixture
    var table = UpdateTableState()

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if !fixture.packages.isEmpty {
                    UpdateGroupHeader(title: tr("Aktualizacje"), tint: .wegaSuccess, count: fixture.packages.count)
                    ForEach(table.ordered(fixture.packages, protection: ["Firefox": .protected])) { item in
                        PackageRow(name: item.name, currentVersion: item.from, latestVersion: item.to,
                                   isSelected: fixture.selected.contains(item.key), isInspected: item.key == "c:firefox",
                                   rollback: item.kind == .cask ? .protected : nil,
                                   source: source(item.kind), onToggle: {}, onIgnore: {})
                        Divider()
                    }
                }
                if !fixture.manual.isEmpty {
                    UpdateGroupHeader(title: tr("U producenta"), tint: .wegaToffee, count: fixture.manual.count)
                    ForEach(table.ordered(fixture.manual, replacementKeys: []), id: \.path) { app in
                        PackageRow(name: app.name, token: app.path.path, currentVersion: app.installedVersion,
                                   latestVersion: app.availableVersion, source: manualSource(app))
                        Divider()
                    }
                }
            }
        }
        .disabled(fixture.isChecking)
    }

    private func manualSource(_ app: ManualOutdatedApp) -> String {
        if app.origin == .brew { return "Homebrew → " + tr("U producenta") }
        if case .cask = app.source { return tr("U producenta") + " → Homebrew" }
        return tr("U producenta")
    }

    private func source(_ kind: OutdatedItem.Kind) -> String {
        switch kind {
        case .cask: "Homebrew"
        case .formula: "Homebrew CLI"
        case .appStore: "App Store"
        case .npm: "npm"
        }
    }
}

struct UpdatePreviewPanel: View {
    let scenario: UpdatePreviewScenario

    var body: some View {
        let fixture = scenario.fixture
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                WegaHead(size: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fixture.panel.statusText).font(.wega(.body, weight: .semibold))
                    if let last = fixture.lastCheck {
                        Text(CheckedAtCopy.checked(at: last, now: UpdatePreviewFixture.checkedAt))
                            .font(.wega(.footnote)).foregroundStyle(.secondary)
                    }
                }
            }
            if let report = fixture.report {
                UpdateRunRecap(report: report, onShow: {})
            }
            if !fixture.entries.isEmpty {
                WegaCard {
                    ForEach(fixture.entries.prefix(MenuBarPanel.maxListedApps), id: \.key) { entry in
                        MenuBarPanelRow(entry: entry)
                        if entry.key != fixture.entries.prefix(MenuBarPanel.maxListedApps).last?.key { Divider() }
                    }
                    .padding(.horizontal, 6)
                }
                if let overflow = MenuBarPanel.overflowLine(total: fixture.entries.count) {
                    Text(overflow).font(.wega(.footnote)).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button(tr("Sprawdź teraz"), action: {}).buttonStyle(WegaPrimaryButtonStyle())
                    .disabled(fixture.isChecking)
                Button(tr("Otwórz Wegę"), action: {}).buttonStyle(WegaSecondaryButtonStyle())
            }
            Divider()
            HStack {
                Text(tr("Wyłączone"))
                Spacer()
                Button(tr("Zakończ Wegę"), action: {}).buttonStyle(.borderless)
            }
            .font(.wega(.footnote))
        }
        .padding(12)
        .frame(width: WegaLayout.menuBarPanelWidth, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor),
                    in: RoundedRectangle(cornerRadius: WegaLayout.menuBarPanelRadius))
        .transaction { $0.disablesAnimations = true }
    }
}

struct UpdatePreviewSummary: View {
    let scenario: UpdatePreviewScenario

    var body: some View {
        let fixture = scenario.fixture
        VStack(spacing: WegaLayout.sectionSpacing) {
            UpdatePreviewBand(fixture: fixture)
            if let report = fixture.report {
                UpdateRunSummaryHeader(remainingCount: fixture.entries.count, categoryHasRows: true,
                                       onClose: {}, onShowAll: {})
                UpdatePreviewReportRows(report: report)
            } else {
                if fixture.packages.contains(where: { $0.key == "c:firefox" }) {
                    PlanPreviewCaskRow(token: "firefox", download: nil, protection: .protected,
                                       mayNeedPassword: false, size: fixture.downloadSize)
                }
                UpdatePreviewList(fixture: fixture)
            }
        }
        .padding(WegaLayout.listGutter)
        .transaction { $0.disablesAnimations = true }
    }
}

private struct UpdatePreviewReportRows: View {
    let report: UpdateRunReport

    var body: some View {
        ScrollView {
            LazyVStack(spacing: WegaLayout.sectionSpacing) {
                group(.needsAttention, title: tr("Wymaga uwagi"), tint: .wegaDanger)
                group(.notStarted, title: tr("Nie zaczęłam"), tint: .wegaToffee)
                group(.updated, title: tr("Zaktualizowano"), tint: .wegaSuccess)
            }
        }
    }

    @ViewBuilder
    private func group(_ group: UpdateRunReport.Group, title: String, tint: Color) -> some View {
        let entries = report.entries(in: group)
        if !entries.isEmpty {
            WegaCard {
                UpdateGroupHeader(title: title, tint: tint, count: entries.count)
                ForEach(entries) { entry in
                    UpdateRunResultRow(entry: entry, undo: nil, isUndoing: false,
                                       onTrust: entry.offersPublisherTrust ? {} : nil, onUndo: nil)
                    if entry.id != entries.last?.id { Divider() }
                }
            }
        }
    }
}

private struct UpdatePreviewGallery<Content: View>: View {
    @State private var scenario = UpdatePreviewScenario.eightResults
    let content: (UpdatePreviewScenario) -> Content

    var body: some View {
        VStack {
            Picker(selection: $scenario) {
                ForEach(UpdatePreviewScenario.allCases, id: \.self) { value in
                    Text(verbatim: value.rawValue).tag(value)
                }
            } label: {
                Image(systemName: "rectangle.stack")
            }
            .fixedSize()
            content(scenario)
        }
    }
}

#Preview("Updates") {
    UpdatePreviewGallery { UpdatePreviewWindow(scenario: $0).frame(width: 940, height: 640) }
}
#Preview("Menu bar") {
    UpdatePreviewGallery { UpdatePreviewPanel(scenario: $0) }
}
#Preview("Update summary") {
    UpdatePreviewGallery { UpdatePreviewSummary(scenario: $0).frame(width: 940, height: 640) }
}
#endif
