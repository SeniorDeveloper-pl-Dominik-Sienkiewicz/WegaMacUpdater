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
    @State private var aiToolsHistory = AIToolsOperationHistory.loaded([])
    @State private var filter = AIToolsHistoryFilter.all
    @State private var loading = true
    @State private var revision = 0
    @State private var collapsed = false
    @State private var undoTarget: UndoableUpdate?
    @State private var confirming = false
    let onNavigate: (SidebarTab) -> Void
    var onDiagnostics: ((HistoryDiagnostics) -> Void)?
    var journal = UpdateRunJournal()
    var operations = UpdateOperationStore.shared
    /// The app's one journal of AI operations; without it the history shows apps only.
    var aiToolsJournal: (any AIToolsOperationHistoryReading)?

    var body: some View {
        VStack(spacing: 12) {
            ToolMiniBand(
                title: tr("Historia"), summary: summary,
                action: ToolMiniBandAction(title: tr("Dostępne kopie")) { onNavigate(.rollback) },
                state: unreadable ? .failed : isEmpty ? .empty : .calm, isCollapsed: collapsed
            )
            .padding([.horizontal, .top], WegaLayout.listGutter)
            ScanBannerHost(onNavigate: onNavigate)
            if loading {
                ProgressView().frame(maxHeight: .infinity)
            } else if isEmpty && !unreadable {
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
        .onReceive(NotificationCenter.default.publisher(for: AIToolsOperationJournal.didChange).receive(on: RunLoop.main)) { _ in revision += 1 }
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

    private var aiToolsEntries: [AIToolsOperationHistoryEntry] {
        if case .loaded(let entries) = aiToolsHistory { entries } else { [] }
    }

    private var hasAITools: Bool { aiToolsHistory != .loaded([]) }

    private var isEmpty: Bool { days.isEmpty && !hasAITools }

    /// Without AI operations there are no filters, so an earlier choice must not hide the apps.
    private var shownFilter: AIToolsHistoryFilter { hasAITools ? filter : .all }

    private func reload() async {
        let result = await Task.detached(priority: .userInitiated) { [journal, operations] in
            (journal.history(), operations.operations())
        }.value
        let aiTools = await aiToolsJournal?.history() ?? .loaded([])
        guard !Task.isCancelled else { return }
        aiToolsHistory = aiTools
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
                if hasAITools {
                    HStack(spacing: 6) {
                        ForEach(AIToolsHistoryFilter.allCases, id: \.self) { option in
                            WegaPill(label: AIToolsHistoryText.label(option), value: option, selection: $filter)
                        }
                    }
                }
                if aiToolsHistory == .unreadable {
                    HStack {
                        Text(AIToolsHistoryText.unreadable).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(tr("Odśwież")) { revision += 1 }
                    }
                }
                if shownFilter == .all && unreadable {
                    HStack {
                        Text(tr("Sprawdź dostęp do pliku update-history.json. Dostępne kopie możesz przeglądać osobno."))
                        Spacer()
                        Button(tr("Odśwież")) { revision += 1 }
                    }
                }
                if shownFilter == .all && !unreadable {
                    RunDiagnosticsView(report: diagnostics)
                }
                if shownFilter == .all && !reliability.sources.isEmpty {
                    UpdateReliabilityView(history: reliability)
                }
                ForEach(AIToolsHistoryDay.days(apps: days, aiTools: aiToolsEntries, filter: shownFilter, calendar: calendar)) { day in
                    Text(day.date.formatted(Date.FormatStyle(date: .complete, time: .omitted,
                                                             locale: Locale(identifier: LocalizedStrings.current.rawValue),
                                                             calendar: calendar, timeZone: calendar.timeZone)))
                        .font(.wega(.headline))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(day.entries) { entry in
                        switch entry {
                        case .app(let event): card(event)
                        case .aiTools(let operation): AIToolsHistoryCard(entry: entry, text: AIToolsHistoryText(operation))
                        }
                    }
                }
            }
            .padding(.horizontal, WegaLayout.listGutter)
            .padding(.bottom, WegaLayout.listGutter)
        }
    }

    private func card(_ event: UpdateHistoryTimeline.Event) -> some View {
        UpdateHistoryCard(event: event, copies: scan.undoableUpdates, now: scan.dependencies.now(),
                          onDiagnostics: onDiagnostics, onCopies: { onNavigate(.rollback) }, onUndo: { copy in
            undoTarget = copy
            confirming = true
        })
        .disabled(scan.updating || scan.undoBusy != nil || scan.manualBusy != nil || scan.startupRecoveryPending)
    }
}
