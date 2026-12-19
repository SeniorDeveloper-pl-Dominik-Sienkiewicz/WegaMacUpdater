import SwiftUI
import AppKit
import MacUpdaterCore

extension LogLevelFilter {
    var label: String {
        switch self {
        case .all:           return tr("Wszystkie")
        case .warningsAndUp: return tr("Ostrzeżenia+")
        case .errorsOnly:    return tr("Tylko błędy")
        }
    }
}

/// Przycinanie zaznaczenia do tego, co użytkownik faktycznie widzi.
///
/// Wydzielone z widoku, bo to jedyna reguła w tej zakładce, którą da się złamać cicho:
/// bez niej można zaznaczyć pięć wpisów, zmienić filtr i wysłać dwanaście.
enum LogSelection {
    static func pruned(_ selection: Set<LogEntry.ID>, toVisible visible: [LogEntry]) -> Set<LogEntry.ID> {
        selection.intersection(Set(visible.map(\.id)))
    }
}

struct LogsView: View {
    @ObservedObject var store = LogStore.shared
    var onWegaState: ((WegaState) -> Void)?
    var initialFilter: LogLevelFilter = .all
    var context: HistoryDiagnostics?
    var onReturn: (() -> Void)?
    @Environment(\.openSettings) private var openSettings
    @State private var narrowed = true

    private var related: [LogEntry]? {
        narrowed && filter == .errorsOnly ? context?.matching(store.entries) : nil
    }

    @State private var filter: LogLevelFilter = .all
    @State private var search: String = ""
    @State private var confirmingClear = false
    @State private var selection: Set<LogEntry.ID> = []
    @State private var reportController: BugReportController?
    /// UXP-23 — ⌘F focuses the search field below.
    @FocusState private var searchFocused: Bool
    // OBS-02 — "Kopiuj" hands over the 2000 lines currently on screen. The export hands over
    // both log files plus the environment they were produced in, redacted.
    @State private var diagnosticsExport = DiagnosticsExportController()
    @State private var bandCollapsed = false

    private var visible: [LogEntry] {
        // Najnowsze na górze.
        filterLogEntries(related ?? store.entries, level: filter, search: search).reversed()
    }

    var body: some View {
        VStack(spacing: 0) {
            band
                .padding([.top, .horizontal], 16)
                .padding(.bottom, 12)
            if let onReturn {
                HStack {
                    Button(action: onReturn) { Label(tr("Historia"), systemImage: "chevron.left") }
                    if related != nil {
                        Text(tr("Błędy tej operacji"))
                        Button(tr("Pokaż wszystkie błędy")) { narrowed = false }
                    } else {
                        Text(tr("Filtr ogólny") + " · " + filter.label)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
            }
            toolbar
            DiagnosticsExportStatusRow(controller: diagnosticsExport)
                .padding(.horizontal, 16)
                .padding(.vertical, diagnosticsExport.outcome == nil || diagnosticsExport.outcome == .cancelled ? 0 : 6)
            if let reason = logEmptyReason(totalCount: store.entries.count, visibleCount: visible.count) {
                emptyState(reason)
            } else {
                WegaCard(padded: false) {
                    List(visible, selection: $selection) { entry in
                        LogRow(entry: entry)
                            .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .scrollEdgeEffectStyle(.soft, for: .top)
                }
                .padding([.horizontal, .bottom], 16)
            }
        }
        .onGeometryChange(for: Bool.self) { ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height) } action: { bandCollapsed = $0 }
        .wegaCompanionHidden(Self.hidesCompanion(logEmptyReason(totalCount: store.entries.count, visibleCount: visible.count)))
        // UX-11c — native `.searchable` in place of the toolbar's hand-built search field.
        .searchable(text: $search, prompt: tr("Szukaj w logach…"))
        .searchFocused($searchFocused)
        .receivesSearchFocusRequests(on: .logs) { searchFocused = true }
        .onAppear {
            filter = initialFilter
            onWegaState?(WegaState(pose: .sniff, line: tr("Zaglądam do notatek…")))
        }
        .onChange(of: filter) { _, _ in selection = LogSelection.pruned(selection, toVisible: visible) }
        .onChange(of: search) { _, _ in selection = LogSelection.pruned(selection, toVisible: visible) }
        .sheet(item: $reportController) { controller in
            BugReportSheet(controller: controller) { reportController = nil }
        }
        // UXP-27 — clearing the logs is a removal confirmation: the ball waits while it is open.
        .wegaAttention(confirmingClear)
    }

    /// Either empty state draws the large head, so the sidebar's card steps aside.
    static func hidesCompanion(_ emptyReason: LogEmptyReason?) -> Bool {
        emptyReason != nil
    }

    private var errorCount: Int { store.entries.filter { $0.level == .error }.count }

    private var band: some View {
        ToolMiniBand(
            title: tr("Logi"),
            summary: trf("Wpisy: %@ · błędy: %@", "\(store.entries.count)", "\(errorCount)"),
            action: ToolMiniBandAction(title: tr("Zgłoś błąd…")) { startReport() },
            state: store.entries.isEmpty ? .empty : .calm,
            isCollapsed: bandCollapsed
        )
    }

    /// The pills and the quiet trash button share a line; the three secondary actions fit
    /// beside them only in a wide window, so they drop to a line of their own otherwise.
    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                levelPills
                Spacer(minLength: 8)
                secondaryActions
                clearButton
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    levelPills
                    Spacer(minLength: 8)
                    clearButton
                }
                HStack(spacing: 8) {
                    secondaryActions
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var levelPills: some View {
        HStack(spacing: 6) {
            ForEach(LogLevelFilter.allCases) { level in
                WegaPill(label: level.label, value: level, selection: $filter)
            }
        }
    }

    @ViewBuilder
    private var secondaryActions: some View {
        Button {
            SettingsRoute.shared.open(.diagnostics, with: openSettings)
        } label: { Label(tr("Diagnostyka"), systemImage: "gearshape") }
        .help(tr("Diagnostyka"))
        Button { revealInFinder() } label: { Label(tr("Pokaż w Finderze"), systemImage: "folder") }
            .buttonStyle(WegaSecondaryButtonStyle())
        Button { copyVisible() } label: { Label(tr("Kopiuj"), systemImage: "doc.on.doc") }
            .buttonStyle(WegaSecondaryButtonStyle())
        Button {
            Task { await diagnosticsExport.export() }
        } label: {
            Label(tr("Eksportuj diagnostykę"), systemImage: "shippingbox")
        }
        .buttonStyle(WegaSecondaryButtonStyle())
        .disabled(diagnosticsExport.isExporting)
        .help(tr("Zapisuje paczkę zip z oboma plikami logów i kontekstem środowiska. Wykryte dane wrażliwe zastępuję znacznikami."))
    }

    private var clearButton: some View {
        Button { confirmingClear = true } label: {
            Image(systemName: "trash")
                .foregroundStyle(Color.wegaDanger)
                .frame(minWidth: WegaLayout.pillHeight, minHeight: WegaLayout.pillHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Wyczyść"))
        .help(tr("Wyczyść"))
        .confirmationDialog(tr("Wyczyścić logi?"), isPresented: $confirmingClear) {
            Button(tr("Wyczyść"), role: .destructive) { clearLog() }
            Button(tr("Anuluj"), role: .cancel) { /* tylko zamyka dialog */ }
        }
    }

    // UX-06 — an empty log and a filter that hides everything are different situations, so
    // each gets its own state: "nothing has happened yet" rests, "nothing matches the filter"
    // offers a way back to the full list.
    @ViewBuilder
    private func emptyState(_ reason: LogEmptyReason) -> some View {
        switch reason {
        case .noEntries:
            EmptyHero(
                pose: .idle,
                title: tr("Cicho jak makiem zasiał — żadnych zdarzeń."),
                message: tr("Wpisy pojawią się tu, gdy Wega zacznie pracować."),
                compact: true
            )
        case .noFilterMatches:
            EmptyHero(
                pose: .sniff,
                title: tr("Nic nie pasuje do filtra."),
                message: tr("Zmień poziom lub frazę wyszukiwania, żeby zobaczyć więcej zdarzeń."),
                action: AnyView(
                    Button(tr("Wyczyść filtr")) {
                        filter = .all
                        search = ""
                    }
                    .buttonStyle(WegaSecondaryButtonStyle())
                ),
                compact: true
            )
        }
    }

    private func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([store.logFileURL])
    }

    private func copyVisible() {
        let text = visible.map(\.fileText).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Czyszczenie logu zabiera ze sobą zaznaczenie — ta sama zasada, co przy zmianie
    /// filtra: zaznaczone może być wyłącznie to, co użytkownik nadal widzi. Bez tego
    /// zgłoszenie dołączyłoby wpisy, których już nie ma.
    private func clearLog() {
        store.clear()
        selection.removeAll()
    }

    private func startReport() {
        let selected = visible.filter { selection.contains($0.id) }
                              .sorted { $0.date < $1.date }
        reportController = BugReportController(entries: selected)
    }
}

/// Jeden wiersz logu: płaska linia albo, gdy wpis niesie strukturalny detal, `WegaDisclosure`
/// go rozwijająca.
///
/// Własny `View`, bo rozwinięcie jest stanem per wiersz, a `List`/`ForEach` nie dają miejsca
/// na `@State` per element inaczej niż wydzielając go do osobnego typu. `WegaDisclosure`
/// zamiast `DisclosureGroup`, żeby cel kliknięcia był całym nagłówkiem, nie samym chevronem —
/// `UX02ActionableControlsTests.noDisclosureGroupSurvivesInTheAppTarget` pilnuje tego w całym
/// celu aplikacji.
private struct LogRow: View {
    let entry: LogEntry

    @State private var isExpanded = false

    var body: some View {
        if let detail = entry.detail {
            WegaDisclosure(isExpanded: $isExpanded) {
                Text(detail.continuationLines.joined(separator: "\n"))
                    .font(.wega(.footnote, monospaced: true))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 8)
            } label: {
                rowLine(entry)
            }
        } else {
            rowLine(entry)
        }
    }

    private func rowLine(_ e: LogEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(Self.timeFormatter.string(from: e.date))
                .font(.wega(.subheadline, monospaced: true)).foregroundStyle(.tertiary)
                .frame(width: 64, alignment: .leading)
            Text(e.level.rawValue.uppercased())
                .font(.wega(.footnote, weight: .bold, monospaced: true))
                .foregroundStyle(levelColor(e.level))
                .frame(width: 64, alignment: .leading)
            Text(e.category.label)
                .font(.wega(.footnote, weight: .medium))
                .foregroundStyle(Color.wegaHoney)
                .frame(width: 84, alignment: .leading)
            Text(e.message)
                .font(.wega(.subheadline, monospaced: true))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
    }

    private func levelColor(_ level: LogLevel) -> Color {
        switch level {
        case .error:        return Color.wegaDanger
        case .warning:      return Color.wegaToffee
        case .info, .debug: return .secondary
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()
}
