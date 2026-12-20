import AppKit
import SwiftUI
import MacUpdaterCore

/// The Cleanup ("Porządki") destination: why one tool appears several times in System Settings →
/// Files and Folders, and what an update left behind. It binds `CleanupStore`'s state and sends
/// its intents; the report's texts, the sheet's content and the removal decisions come from
/// `CleanupPresentation`. The store runs one operation at a time, so every control that starts
/// one is enabled only while it is idle.
struct CleanupView: View {
    let onWegaState: (WegaState) -> Void
    /// Opens "Odinstaluj aplikacje" with the app at this bundle preselected.
    var onUninstallApp: (URL) -> Void = { _ in }
    var onReviewAppCopies: (String) -> Void = { _ in }

    @EnvironmentObject private var store: CleanupStore
    @EnvironmentObject private var inventory: InventoryStore
    @State private var duplicateReview: UUID?
    /// The Settings switch for the Files and Folders map; the section follows it, not the stored report.
    @AppStorage(CleanupTCCMap.enabledKey) private var tccMapEnabled = CleanupTCCMap.enabledByDefault
    @State private var showsPathWarning = false
    @State private var exportError: String?
    @State private var copiedCommand: String?
    @State private var search = ""
    @State private var inspectedTool: String?
    @State private var selection = CleanupSelection()
    @State private var space = CleanupSpaceChange()
    /// Set by the band's "Przejrzyj i posprzątaj": the ticked items the review sheet lists.
    @State private var reviewing: CleanupReviewRequest?
    /// Whether the tools batch's lines show above the list; a scan the user starts hides them.
    @State private var showsBatchLines = false
    @State private var bandCollapsed = false
    private var page: CleanupPage { store.filePage }
    @FocusState private var searchFocused: Bool

    private var isIdle: Bool { store.phase == .idle }
    /// Whether the active pill's own store is free to start something.

    var body: some View {
        Group {
            if page == .installers || (page == .tools && store.report == nil) {
                pages
            } else {
                pages
                    .searchable(text: $search, prompt: page == .tools ? tr("Szukaj narzędzia lub ścieżki…") : tr("Szukaj pliku lub projektu…"))
                    .searchFocused($searchFocused)
                    .receivesSearchFocusRequests(on: .cleanup) { searchFocused = true }
            }
        }
        .onGeometryChange(for: Bool.self) { ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height) } action: { bandCollapsed = $0 }
        .alert(tr("Odczytać PATH z powłoki?"), isPresented: $showsPathWarning) {
            Button(tr("Odczytaj PATH")) { store.readPath() }
            Button(tr("Anuluj"), role: .cancel) {}
        } message: {
            Text(tr("Wega raz uruchomi konfigurację Twojej powłoki (np. ~/.zshrc), żeby odczytać PATH. Jeśli teraz pojawi się jakieś pytanie lub okno, pochodzi ono z tej konfiguracji, nie z Wegi. Zapisana zostanie tylko lista katalogów PATH."))
        }
        .sheet(isPresented: isReviewing) { reviewSheet }
        .wegaAttention(isReviewing.wrappedValue || showsPathWarning || !errorMessages.isEmpty)
        .onChange(of: store.phase) { old, new in announce(from: old, to: new) }
        .onChange(of: store.lastBatch) { _, new in showsBatchLines = new != nil }
        .onAppear {
            selection.show(page.pill)
            store.applyTCCMapSetting()
        }
        .onChange(of: store.duplicateReviewRequest, initial: true) { _, request in
            guard let request else { return }
            store.duplicateReviewRequest = nil
            guard isIdle else { return }
            store.filePage = .tools
            search = ""
            inspectedTool = nil
            duplicateReview = request
        }
        .onChange(of: search) { if !search.isEmpty { duplicateReview = nil } }
        .onChange(of: page) {
            if page != .tools { duplicateReview = nil }
            search = ""
            selection.show(page.pill)
        }
    }

    private var pages: some View {
        VStack(spacing: 0) {
            Group {
                if page == .tools {
                    let band = toolsBand
                    CleanupBand(content: band, isCollapsed: bandCollapsed, isIdle: isIdle,
                                onReview: reviewSelection, recheck: band.state == .empty ? toolsRecheck : nil)
                } else {
                    CleanupFileBand(page: page, review: fileReview, selection: selection, isCollapsed: bandCollapsed, onReview: reviewSelection)
                }
            }
            .padding([.top, .horizontal], 16)
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(CleanupPage.allCases, id: \.self) { page in
                        WegaPill(label: page.pill.title, value: page, selection: $store.filePage)
                    }
                }
                .disabled(!isIdle)
                Spacer()
                if page == .tools { toolsControls }
            }
            .padding([.top, .horizontal], 16)
            if page == .tools, let measurement = inventory.footprintMeasurement,
               !inventory.isScanning, measurement.readAt == inventory.lastReadAt {
                InventorySpaceDetails(measurement: measurement)
                    .font(.wega(.footnote))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }
            CleanupDetails(selection: selection, page: page, report: store.report,
                           review: fileReview, home: store.home, mapEnabled: tccMapEnabled, space: $space)
            if page == .tools {
                toolsPage
            } else {
                CleanupFileReviewView(page: page, search: search, home: store.home, store: fileReview, selection: $selection)
                    .id(page)
            }
        }
    }

    private var fileReview: CleanupFileReviewStore {
        page == .installers ? store.installerReview : store.xcodeReview
    }

    // MARK: - Band

    // MARK: - Review

    /// The band's "Przejrzyj i posprzątaj": the review lists every ticked item of the active pill,
    /// including any search hides, as they stand now.
    private func reviewSelection() {
        if page == .tools {
            guard let report = store.report else { return }
            reviewing = .tools(CleanupReviewList.findings(selected: selection, in: report, home: store.home, mapEnabled: tccMapEnabled))
        } else {
            reviewing = .files(CleanupReviewList.files(selected: selection, in: fileReview.files ?? []), fileReview)
        }
    }

    /// Open while a review is shown and while a tools batch waits at an item in use, so the
    /// in-use step is never left without its sheet.
    private var isReviewing: Binding<Bool> {
        Binding(get: { reviewing != nil || store.pausedBatch != nil }, set: { if !$0 { reviewing = nil } })
    }

    @ViewBuilder
    private var reviewSheet: some View {
        switch reviewing {
        case .files(let files, let review):
            CleanupFilesReviewSheet(store: review, files: files, home: store.home) { reviewing = nil }
        case .tools(let findings):
            CleanupToolsReviewSheet(store: store, findings: findings) { reviewing = nil }
        case nil:
            CleanupToolsReviewSheet(store: store, findings: []) { reviewing = nil }
        }
    }

    /// A scan the user starts hides the last batch's lines; the batch's own rescan keeps them.
    private func scanTools() {
        showsBatchLines = false
        store.scan()
    }

    /// What the band says on the tools pill: the scan, the clean result or the ticked findings.
    private var toolsBand: CleanupBandContent {
        let review = store.report.map(toolsReview)
        return CleanupBandContent(
            selection: selection, selectable: review?.selectable ?? [],
            progress: store.phase == .scanning || store.phase == .readingPath ? CleanupPresentation.progressText(store.phase) : nil,
            emptySummary: toolsEmptySummary(review)
        )
    }

    private func toolsEmptySummary(_ review: CleanupToolsReview?) -> String? {
        guard let report = store.report, let review else { return tr("Jeszcze nie sprawdzone") }
        guard Self.isClean(review) else { return nil }
        return trf("Nic do sprzątnięcia · ostatnio sprawdzone %@", CleanupPresentation.dateText(report.createdAt))
    }

    /// Nothing to act on, no scan note and no answer about a checked tool: Wega's clean moment.
    private static func isClean(_ review: CleanupToolsReview) -> Bool {
        review.count == 0 && review.warnings.isEmpty && review.inspectedToolMessage == nil
    }

    private var toolsRecheck: ToolMiniBandAction {
        ToolMiniBandAction(title: store.report == nil ? tr("Sprawdź narzędzia") : tr("Sprawdź ponownie")) { scanTools() }
    }

    // MARK: - Tools page

    private func toolsReview(_ report: CleanupReport) -> CleanupToolsReview {
        CleanupToolsReview(report: report, home: store.home, mapEnabled: tccMapEnabled, search: search, inspectedTool: inspectedTool)
    }

    /// The tools page's own controls beside the pills: stop a scan, scan again, the report's options.
    @ViewBuilder
    private var toolsControls: some View {
        if store.phase == .scanning || store.phase == .readingPath {
            Button(tr("Anuluj")) { store.cancel() }
        }
        if let report = store.report {
            Button { scanTools() } label: {
                Label(tr("Sprawdź ponownie"), systemImage: "arrow.clockwise").labelStyle(.iconOnly)
            }
            .help(tr("Sprawdź ponownie"))
            .disabled(!isIdle)
            reportMenu(report)
        }
    }

    @ViewBuilder
    private var toolsPage: some View {
        messages.padding(.top, 8)
        if let removed = batchLines.removed {
            CleanupBatchRemovedLine(text: removed).padding([.top, .horizontal], 16)
        }
        if let report = store.report {
            let review = toolsReview(report)
            if duplicateReview != nil && !review.cards.contains(where: { $0.kind == .duplicateApplications }) {
                Text(tr("W raporcie nie ma duplikatów aplikacji do przejrzenia."))
                    .font(.wega(.callout)).padding(.top, 8)
            }
            if Self.isClean(review) && search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                EmptyHero(title: tr("Czysto! Nic tu po mnie."), message: tr("Wrócę z miotłą, gdy coś się nazbiera."), compact: true)
            } else {
                Text(review.headline + " · " + CleanupPresentation.scanDateText(report.createdAt))
                    .font(.wega(.subheadline)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.top, .horizontal], 16)
                CleanupToolsResultsView(review: review, searching: !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                        actions: actions, duplicateReview: duplicateReview)
            }
        } else if store.phase == .scanning {
            Text(tr("Przeglądam katalogi z PATH i wersje narzędzi. Niczego nie zmieniam."))
                .font(.wega(.callout)).foregroundStyle(.secondary)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            if duplicateReview != nil {
                Text(tr("Sprawdź narzędzia, aby zobaczyć duplikaty aplikacji."))
                    .font(.wega(.callout)).padding(.top, 8)
            }
            EmptyHero(pose: .idle, title: tr("Porządki w narzędziach"),
                      message: tr("Wega poszuka dodatkowych kopii i plików po aktualizacjach."), compact: true)
        }
    }

    private func reportMenu(_ report: CleanupReport) -> some View {
        Menu {
            Text(CleanupPresentation.headline(report.totals))
            Text("PATH: " + CleanupPresentation.pathHint(report.path, now: .now))
            Button(tr("Odczytaj PATH")) { showsPathWarning = true }.disabled(!isIdle)
            Divider()
            Button(tr("Raport tekstowy…")) { export(.text) }
            Button(tr("Raport JSON…")) { export(.json) }
        } label: {
            Label(tr("Opcje raportu"), systemImage: "ellipsis.circle")
                .labelStyle(.iconOnly)
        }
        .fixedSize()
        .help(tr("Opcje raportu"))
    }

    private var actions: CleanupFindingActions {
        CleanupFindingActions(
            canAct: isIdle, copiedCommand: copiedCommand, selection: $selection,
            onCopy: copy, onKeep: { store.keep($0) },
            onUninstallApp: onUninstallApp, onReviewAppCopies: onReviewAppCopies,
            onCheckPath: { name in
                inspectedTool = name
                showsPathWarning = true
            }
        )
    }

    /// What went wrong, top to bottom. One list for the banners and for Wega's ball (UXP-27),
    /// so a new error cannot show without also holding it.
    private var errorMessages: [String] {
        [
            store.lastScanFailed ? tr("Skan nie powiódł się. Poprzedni wynik, jeśli był, zostaje na ekranie.") : nil,
            CleanupPresentation.pathReadMessage(store.pathReadResult),
            exportError,
            batchLines.stopped,
        ].compactMap { $0 }
    }

    private var batchLines: CleanupBatchLines {
        showsBatchLines ? CleanupBatchLines(tools: store.lastBatch) : CleanupBatchLines(removed: nil, stopped: nil)
    }

    private var messages: some View {
        VStack(spacing: 8) {
            ForEach(errorMessages, id: \.self) { ErrorBanner(message: $0) }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Intents

    /// The command goes to the pasteboard only; Wega never runs it.
    private func copy(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copiedCommand = command
    }

    private func export(_ format: CleanupPresentation.ExportFormat) {
        guard let report = store.report else { return }
        exportError = nil
        let panel = NSSavePanel()
        panel.nameFieldStringValue = format.fileName
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try format.data(report, home: store.home, tccMapEnabled: tccMapEnabled).write(to: url, options: .atomic)
        } catch {
            exportError = trf("Nie udało się zapisać pliku: %@", error.localizedDescription)
        }
    }

    private func announce(from old: CleanupStore.Phase, to new: CleanupStore.Phase) {
        if new == .scanning {
            onWegaState(WegaState(pose: .sniff, line: tr("Węszę po katalogach z narzędziami…")))
        } else if old == .scanning, new == .idle {
            onWegaState(CleanupPresentation.scanEndedState(failed: store.lastScanFailed, cancelled: store.lastScanCancelled))
        }
    }
}

/// The ticked items the review sheet lists, captured as it opens; a file pill's review also
/// carries the store that trashes them.
private enum CleanupReviewRequest {
    case tools([CleanupFinding])
    case files([ReviewedCleanupFile], CleanupFileReviewStore)
}

/// The calm count line a completed batch leaves above the refreshed list.
struct CleanupBatchRemovedLine: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "checkmark.circle")
            .font(.wega(.subheadline))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The Porządki mini-band for one pill. Calm, its honey button opens the review of the ticked
/// items and waits until something is ticked; empty, it offers `recheck`. While it is empty or
/// scanning, Wega is on the band, so the sidebar's card steps aside.
private struct CleanupBand: View {
    let content: CleanupBandContent
    let isCollapsed: Bool
    let isIdle: Bool
    let onReview: () -> Void
    let recheck: ToolMiniBandAction?

    var body: some View {
        ToolMiniBand(title: tr("Porządki"), summary: isCollapsed ? content.collapsedSummary : content.summary,
                     action: action, state: content.state, isCollapsed: isCollapsed)
            .disabled(content.state == .calm && !(content.canReview && isIdle))
            .wegaCompanionHidden(content.hidesCompanion)
    }

    private var action: ToolMiniBandAction? {
        if content.state == .empty { return recheck }
        return ToolMiniBandAction(title: tr("Przejrzyj i posprzątaj")) { onReview() }
    }
}

/// The band of a file pill, which follows its own review store.
private struct CleanupFileBand: View {
    let page: CleanupPage
    @ObservedObject var review: CleanupFileReviewStore
    let selection: CleanupSelection
    let isCollapsed: Bool
    let onReview: () -> Void

    var body: some View {
        let files = review.files
        let content = CleanupBandContent(
            selection: selection,
            selectable: (files ?? []).compactMap { CleanupSelection.item(id: $0.id, bytes: $0.bytes, canTrash: $0.canTrash) },
            progress: review.phase == .scanning ? tr("Skanuję…") : nil,
            emptySummary: files.map { $0.isEmpty ? tr("Nic do sprzątnięcia") : nil } ?? tr("Jeszcze nie sprawdzone")
        )
        CleanupBand(content: content, isCollapsed: isCollapsed, isIdle: review.phase == .idle, onReview: onReview, recheck: recheck)
    }

    /// Scans the pill again with its last request. Before the first scan there is nothing to
    /// repeat: the page itself offers the folder or the scan.
    private var recheck: ToolMiniBandAction? {
        guard review.files != nil else { return nil }
        let request: CleanupFileRequest? = switch page {
        case .xcode: .xcode
        case .installers: review.installerFolder.map { .installers($0, review.allInstallerAges ? .all : .olderThan30Days) }
        case .tools: nil
        }
        return request.map { request in ToolMiniBandAction(title: tr("Sprawdź ponownie")) { review.scan(request) } }
    }
}

/// What the Porządki band shows for the active pill, decided apart from the view: the scan in
/// progress, the empty result, or how many items are ticked and what they free.
struct CleanupBandContent: Equatable {
    let state: ToolMiniBandState
    let summary: String
    /// The collapsed line's shorter "N zaznaczone · X".
    let collapsedSummary: String
    /// Whether "Przejrzyj i posprzątaj" can open: something is ticked and nothing is scanning.
    let canReview: Bool
    /// Empty or scanning, Wega is on the band or the page, so the sidebar's card steps aside.
    var hidesCompanion: Bool { state == .empty || state.isScanning }

    init(selection: CleanupSelection, selectable: [CleanupSelection.Item], progress: String?, emptySummary: String?) {
        if let progress {
            state = .scanning(progress: nil)
            (summary, collapsedSummary) = (progress, progress)
        } else if let emptySummary {
            state = .empty
            (summary, collapsedSummary) = (emptySummary, emptySummary)
        } else {
            state = .calm
            summary = selection.summary(selectable: selectable)
            collapsedSummary = Self.shortSummary(selection, selectable: selectable)
        }
        canReview = state == .calm && !selection.selectedItems(in: selectable).isEmpty
    }

    private static func shortSummary(_ selection: CleanupSelection, selectable: [CleanupSelection.Item]) -> String {
        let count = trp("%@ zaznaczone", selection.selectedItems(in: selectable).count)
        switch selection.total(in: selectable) {
        case .unknown: return count
        case .exact(let bytes): return count + " · " + sizeText(bytes)
        case .atLeast(let bytes): return count + " · " + trf("co najmniej %@", sizeText(bytes))
        }
    }

    private static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// One finding as a family row: its circle when it can be ticked, its name, `~` path and size.
/// Under it, the "zostaw" radio of a copy that offers the choice, the status, the evidence, and
/// the row's own control when it is not a removal: the hand-off to "Odinstaluj aplikacje", a copy
/// button, or a note in its place.
struct CleanupFindingRow: View {
    let row: CleanupPresentation.Row
    let icon: String
    let actions: CleanupFindingActions
    let actionInHeader: Bool
    let approximateOrder: Bool
    var firstInShell: String?

    private var item: CleanupSelection.Item? { CleanupToolsReview.selectableItem(for: row) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WegaFamilyRow(icon: icon, title: title, detail: detailLine, value: row.sizeText,
                          state: item.map { actions.selection.wrappedValue.isSelected($0.id) } == true ? .selected : .normal,
                          isChosen: actions.circle(for: item))
                .textSelection(.enabled)
            VStack(alignment: .leading, spacing: 4) {
                if row.keep != nil || badge != nil {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let keep = row.keep, let id = row.findingID { keepRadio(keep, findingID: id) }
                        if let badge { WegaBadge(label: badge, variant: badgeVariant) }
                    }
                }
                if let evidence, !evidence.isEmpty {
                    Text(evidence).font(.wega(.subheadline)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                control
            }
            .padding(.leading, 48)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, WegaLayout.cardPadding - 8)
        .padding(.vertical, 4)
    }

    /// A copy on `PATH` is named by where it comes from; any other finding by its tool.
    private var title: String {
        if let source = row.finding?.source, row.origin != nil {
            return CleanupToolsReview.friendlySource(source) ?? row.status
        }
        return row.finding?.tool ?? row.title
    }

    private var detailLine: String { title == row.title ? row.detail : row.title }

    /// The finding's evidence, unless the detail line already shows it.
    private var evidence: String? {
        title == row.title ? nil : row.copyDetail ?? row.detail
    }

    private var badge: String? {
        guard let finding = row.finding, finding.detector == .pathDuplicates else { return row.status }
        if finding.id == firstInShell { return tr("Pierwsza w ścieżce Terminala") }
        switch finding.status {
        case .expected where finding.source == .system: return nil
        case .active, .shadowed:
            if approximateOrder { return nil }
            return firstInShell == nil ? row.status : tr("Dalsza w ścieżce Terminala")
        default: return row.status
        }
    }

    private var control: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let note = row.note, note != tr("tylko informacja") {
                Text(note)
                    .font(.wega(.subheadline, monospaced: isCommand))
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
            }
            if !actionInHeader && item == nil { CleanupFindingButton(row: row, actions: actions) }
        }
    }

    /// Choosing the copy that already stays is recorded too, so a later `PATH` change keeps it.
    private func keepRadio(_ keep: CleanupPresentation.KeepControl, findingID: String) -> some View {
        Button { actions.onKeep(findingID) } label: {
            Label(CleanupPresentation.keepTitle, systemImage: keep == .kept ? "largecircle.fill.circle" : "circle")
                .font(.wega(.subheadline))
        }
        .buttonStyle(.borderless)
        .disabled(!actions.canAct)
        .accessibilityLabel(CleanupPresentation.keepAccessibilityLabel(for: row))
        .accessibilityAddTraits(keep == .kept ? .isSelected : [])
    }

    private var isCommand: Bool {
        if case .copyCommand = row.button { return true }
        return false
    }

    private var badgeVariant: WegaBadgeVariant {
        switch row.bucket {
        case .safe: .success
        case .needsDecision: .brew
        case .excluded, nil: .info
        }
    }
}

struct CleanupFindingActions {
    let canAct: Bool
    let copiedCommand: String?
    /// The ticks of the tools pill, which every circle on the page reads and writes.
    let selection: Binding<CleanupSelection>
    let onCopy: (String) -> Void
    let onKeep: (String) -> Void
    let onUninstallApp: (URL) -> Void
    let onReviewAppCopies: (String) -> Void
    let onCheckPath: (String) -> Void

    /// The circle of a selectable item; nil, and no circle, for anything else.
    func circle(for item: CleanupSelection.Item?) -> Binding<Bool>? {
        guard let item else { return nil }
        let selection = selection
        return Binding(get: { selection.wrappedValue.isSelected(item.id) }, set: { _ in selection.wrappedValue.toggle(item.id) })
    }
}

struct CleanupFindingButton: View {
    let row: CleanupPresentation.Row
    let actions: CleanupFindingActions

    var body: some View {
        if let button = row.button {
            Group {
                switch button {
                case .trash, .brew, .brewCleanup:
                    // A removal is ticked on its circle and confirmed in the review sheet.
                    EmptyView()
                case .copyCommand(let command):
                    Button(actions.copiedCommand == command ? tr("Skopiowano") : CleanupPresentation.buttonTitle(button)) {
                        actions.onCopy(command)
                    }
                    .help(CleanupPresentation.effectText(for: .command(command)) ?? "")
                case .uninstallApp(_, let bundle):
                    Button(CleanupPresentation.buttonTitle(button)) { actions.onUninstallApp(bundle) }
                        .disabled(!actions.canAct)
                case .reviewAppCopies(let bundleIdentifier):
                    Button(CleanupPresentation.buttonTitle(button)) { actions.onReviewAppCopies(bundleIdentifier) }
                        .disabled(!actions.canAct)
                }
            }
            .controlSize(.small)
        }
    }
}
