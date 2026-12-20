import Combine
import SwiftUI
import MacUpdaterCore

struct UpdateHistoryView: View {
    @EnvironmentObject private var scan: ScanStore
    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @State private var days: [UpdateHistoryTimeline.Day] = []
    @State private var runCount = 0
    @State private var diagnostics = RunDiagnostics(runs: [])
    @State private var reliability = UpdateReliability(runs: [])
    @State private var unreadable = false
    @State private var loading = true
    @State private var revision = 0
    @State private var collapsed = false
    @State private var undoTarget: UndoableUpdate?
    @State private var confirming = false
    let onNavigate: (SidebarTab) -> Void
    var onDiagnostics: ((HistoryDiagnostics) -> Void)?
    var journal = UpdateRunJournal()
    var operations = UpdateOperationStore.shared

    var body: some View {
        VStack(spacing: 12) {
            ToolMiniBand(
                title: tr("Historia"), summary: summary,
                action: ToolMiniBandAction(title: tr("Dostępne kopie")) { onNavigate(.rollback) },
                state: unreadable ? .failed : days.isEmpty ? .empty : .calm, isCollapsed: collapsed
            )
            .padding([.horizontal, .top], WegaLayout.listGutter)
            ScanBannerHost(onNavigate: onNavigate)
            if loading {
                ProgressView().frame(maxHeight: .infinity)
            } else if days.isEmpty && !unreadable {
                EmptyHero(pose: .idle, title: tr("Brak zapisanych zmian"),
                          message: tr("Tutaj zobaczysz ostatnie 40 przebiegów aktualizacji i wyniki przywracania."), compact: true)
            } else {
                timeline
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: Bool.self) { ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height) } action: { collapsed = $0 }
        .task(id: revision) { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: UpdateRunJournal.didChange).receive(on: RunLoop.main)) { _ in revision += 1 }
        .onChange(of: scenePhase) { _, phase in if phase == .active { revision += 1 } }
        .onChange(of: scan.undoBusy) { _, busy in if busy == nil { revision += 1 } }
        .onChange(of: scan.startupRecoveryPending) { _, pending in if !pending { revision += 1 } }
        .onChange(of: calendar) { revision += 1 }
        .undoConfirmation(target: $undoTarget, isPresented: $confirming)
        .wegaAttention(confirming)
    }

    private var summary: String {
        if loading { return tr("Ostatnie zmiany aplikacji") }
        if unreadable { return tr("Nie można odczytać historii") }
        return trf("Przebiegi: %@ · dostępne kopie: %@", "\(runCount)", "\(scan.undoableUpdates.count)")
    }

    private func reload() async {
        let result = await Task.detached(priority: .userInitiated) { [journal, operations] in
            (journal.history(), operations.operations())
        }.value
        guard !Task.isCancelled else { return }
        let runs: [UpdateJournalEntry]
        switch result.0 {
        case .loaded(let entries): runs = entries
        case .unreadable: runs = []
        }
        unreadable = result.0 == .unreadable
        runCount = runs.count
        diagnostics = RunDiagnostics(runs: runs)
        reliability = UpdateReliability(runs: runs)
        days = UpdateHistoryTimeline.days(runs: runs, operations: result.1, calendar: calendar)
        scan.refreshUndoableUpdates()
        loading = false
    }

    private var timeline: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if unreadable {
                    HStack {
                        Text(tr("Sprawdź dostęp do pliku update-history.json. Dostępne kopie możesz przeglądać osobno."))
                        Spacer()
                        Button(tr("Odśwież")) { revision += 1 }
                    }
                }
                if !unreadable {
                    RunDiagnosticsView(report: diagnostics)
                }
                if !reliability.sources.isEmpty {
                    UpdateReliabilityView(history: reliability)
                }
                ForEach(days) { day in
                    Text(day.date.formatted(Date.FormatStyle(date: .complete, time: .omitted,
                                                             locale: Locale(identifier: LocalizedStrings.current.rawValue),
                                                             calendar: calendar, timeZone: calendar.timeZone)))
                        .font(.wega(.headline))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(day.events) { event in
                        UpdateHistoryCard(event: event, copies: scan.undoableUpdates, now: scan.dependencies.now(),
                                          onDiagnostics: onDiagnostics, onCopies: { onNavigate(.rollback) }, onUndo: { copy in
                            undoTarget = copy
                            confirming = true
                        })
                        .disabled(scan.updating || scan.undoBusy != nil || scan.manualBusy != nil || scan.startupRecoveryPending)
                    }
                }
            }
            .padding(.horizontal, WegaLayout.listGutter)
            .padding(.bottom, WegaLayout.listGutter)
        }
    }
}
