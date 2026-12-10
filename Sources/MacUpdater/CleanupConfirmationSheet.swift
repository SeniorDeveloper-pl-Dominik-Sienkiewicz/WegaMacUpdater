import SwiftUI
import MacUpdaterCore

/// One item of the Porządki review, as the user confirms it: its `~` path(s), size, reason, the
/// exact action and its risk, and what removing it means.
struct CleanupReviewItem: Identifiable, Equatable {
    let id: String
    let icon: String
    let name: String
    let paths: [String]
    let sizeText: String
    let reason: String
    /// For the copy `PATH` uses now: which copy Terminal uses once it is gone.
    let takeover: String?
    let action: String
    let risk: String
    let isHighRisk: Bool
    /// Whether the action can be undone; nil when the action removes nothing.
    let effect: String?
    /// The processes that used the item during the scan, arguments included. Shown live only.
    let processes: [String]

    init(finding: CleanupFinding, home: URL) {
        let confirmation = CleanupPresentation.confirmation(for: finding, home: home)
        id = finding.id
        icon = "wrench.and.screwdriver"
        name = finding.tool
        paths = confirmation.paths
        sizeText = confirmation.sizeText
        reason = confirmation.reason
        takeover = confirmation.takeover
        action = confirmation.action
        risk = confirmation.risk
        isHighRisk = finding.risk == .high
        effect = confirmation.effect
        processes = confirmation.processes
    }

    init(file: ReviewedCleanupFile, home: URL) {
        id = file.id.path
        name = file.name
        paths = [CleanupReportRenderer.tildePath(file.id.path, home: home)]
        sizeText = file.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? tr("rozmiar nieznany")
        switch file {
        case .installer:
            icon = file.id.pathExtension.lowercased() == "pkg" ? "shippingbox" : "opticaldiscdrive"
            reason = tr("Do Kosza trafi wybrany instalator.")
        case .xcode:
            icon = "hammer"
            reason = tr("Do Kosza trafi katalog danych kompilacji wraz z logami i wynikami testów. Xcode ponownie zbuduje projekt przy kolejnym użyciu.")
        }
        takeover = nil
        action = tr("Przenieś do Kosza")
        risk = trf("Ryzyko: %@", tr("niskie"))
        isHighRisk = false
        effect = tr("Możesz go przywrócić do czasu opróżnienia Kosza.")
        processes = []
    }
}

/// What the review lists: every ticked item of the active pill in the page's order, including
/// the ones search hides.
enum CleanupReviewList {
    static func findings(selected: CleanupSelection, in report: CleanupReport, home: URL, mapEnabled: Bool) -> [CleanupFinding] {
        let review = CleanupToolsReview(report: report, home: home, mapEnabled: mapEnabled, search: "", inspectedTool: nil)
        var seen = Set<String>()
        let ids = selected.selectedItems(in: review.selectable).map(\.id).filter { seen.insert($0).inserted }
        let byID = Dictionary(report.findings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    static func files(selected: CleanupSelection, in files: [ReviewedCleanupFile]) -> [ReviewedCleanupFile] {
        files.filter { file in
            CleanupSelection.item(id: file.id, bytes: file.bytes, canTrash: file.canTrash).map { selected.isSelected($0.id) } == true
        }
    }
}

/// Where the review sheet stands: the list before confirming, the batch running, the batch
/// paused at an item in use, or the batch over, which closes the sheet.
enum CleanupReviewStage: Equatable {
    case review
    case working
    case inUse(CleanupPausedBatch)
    case finished

    init(submitted: Bool, isIdle: Bool, paused: CleanupPausedBatch?) {
        if let paused {
            self = .inUse(paused)
        } else if !submitted {
            self = .review
        } else {
            self = isIdle ? .finished : .working
        }
    }

    /// The confirm starts the batch from the list; at an item in use, "Kontynuuj" waits for the
    /// acknowledgement. Only an idle store can start or resume.
    func canConfirm(isIdle: Bool, acknowledged: Bool) -> Bool {
        guard isIdle else { return false }
        switch self {
        case .review: return true
        case .inUse: return acknowledged
        case .working, .finished: return false
        }
    }

    var closesSheet: Bool { self == .finished }

    func confirmTitle(review: String) -> String {
        if case .inUse = self { return tr("Kontynuuj") }
        return review
    }
}

/// The lines a finished batch leaves above the refreshed list: how many items went, and the calm
/// sentence naming the item that stopped it. A cancelled in-use step is not an error.
struct CleanupBatchLines: Equatable {
    let removed: String?
    let stopped: String?

    init(removed: String?, stopped: String?) {
        self.removed = removed
        self.stopped = stopped
    }

    init(tools result: CleanupBatchResult?) {
        let count = result?.removedCount ?? 0
        removed = count > 0 ? CleanupSelection.removedLine(count: count) : nil
        stopped = result?.stop.flatMap { stop in
            CleanupPresentation.outcomeMessage(stop.outcome).map { CleanupSelection.stoppedLine(item: stop.finding.tool, message: $0) }
        }
    }

    init(files result: CleanupFileBatchResult?) {
        let count = result?.trashedCount ?? 0
        removed = count > 0 ? CleanupSelection.removedLine(count: count) : nil
        if case .stopped(_, let stop) = result {
            stopped = CleanupSelection.stoppedLine(item: stop.name, message: stop.message)
        } else {
            stopped = nil
        }
    }
}

/// The review of the ticked tools: the shared destructive sheet over `CleanupStore`'s batch.
struct CleanupToolsReviewSheet: View {
    @ObservedObject var store: CleanupStore
    let findings: [CleanupFinding]
    let onClose: () -> Void

    var body: some View {
        CleanupReviewSheet(
            items: findings.map { CleanupReviewItem(finding: $0, home: store.home) }, confirmTitle: tr("Posprzątaj"),
            isIdle: store.phase == .idle, paused: store.pausedBatch, home: store.home,
            onConfirm: { store.removeBatch(findings.map { CleanupRemovalIntent(finding: $0, inUseAcknowledged: false) }) },
            onResume: store.resumeBatch, onCancelPaused: store.cancelPausedBatch, onClose: onClose
        )
    }
}

/// The review of the ticked files of the installer or Xcode pill, over the file store's batch.
struct CleanupFilesReviewSheet: View {
    @ObservedObject var store: CleanupFileReviewStore
    let files: [ReviewedCleanupFile]
    let home: URL
    let onClose: () -> Void

    var body: some View {
        CleanupReviewSheet(
            items: files.map { CleanupReviewItem(file: $0, home: home) }, confirmTitle: tr("Przenieś do Kosza"),
            isIdle: store.phase == .idle, paused: nil, home: home,
            onConfirm: { store.trashBatch(files) }, onResume: {}, onCancelPaused: {}, onClose: onClose
        )
    }
}

/// Lists every item the batch will take, each with what today's single confirmation showed; the
/// shared sheet's one red button starts the batch. At an item in use it stays open on that item
/// with its processes and the acknowledgement toggle; "Kontynuuj" resumes, "Anuluj" ends the
/// batch. It closes once the batch is over.
private struct CleanupReviewSheet: View {
    let items: [CleanupReviewItem]
    let confirmTitle: String
    let isIdle: Bool
    let paused: CleanupPausedBatch?
    let home: URL
    let onConfirm: () -> Void
    let onResume: () -> Void
    let onCancelPaused: () -> Void
    let onClose: () -> Void

    @State private var submitted = false
    @State private var acknowledged = false

    private var stage: CleanupReviewStage {
        CleanupReviewStage(submitted: submitted, isIdle: isIdle, paused: paused)
    }

    var body: some View {
        let stage = stage
        WegaConfirmationSheet(
            title: title(stage), explanation: explanation(stage), confirmTitle: stage.confirmTitle(review: confirmTitle),
            role: .destructive, isConfirmEnabled: stage.canConfirm(isIdle: isIdle, acknowledged: acknowledged),
            onCancel: { cancel(stage) }, onConfirm: { confirm(stage) },
            content: { content(stage) }
        )
        .interactiveDismissDisabled(stage == .working)
        .onChange(of: stage) { _, new in
            if new.closesSheet { onClose() }
            if case .inUse = new { acknowledged = false }
        }
    }

    private func title(_ stage: CleanupReviewStage) -> String {
        if case .inUse = stage { return tr("Ta pozycja jest teraz w użyciu") }
        return tr("Posprzątać zaznaczone pozycje?")
    }

    private func explanation(_ stage: CleanupReviewStage) -> String {
        if case .inUse = stage {
            return tr("Zatrzymałam się przed nią. Usunę ją tylko, jeśli potwierdzisz poniżej; kolejne pozycje sprawdzę jak wcześniej.")
        }
        return tr("Sprawdzę każdą pozycję jeszcze raz tuż przed usunięciem i zatrzymam się na pierwszej, której nie da się usunąć.")
    }

    @ViewBuilder
    private func content(_ stage: CleanupReviewStage) -> some View {
        if case .inUse(let paused) = stage {
            CleanupReviewRow(item: CleanupReviewItem(finding: paused.stop.finding, home: home))
            if case .needsInUseAcknowledgement(let processes) = paused.stop.outcome {
                CleanupInUseAcknowledgement(processes: processes, acknowledged: $acknowledged)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(items) { item in
                        if item.id != items.first?.id { Divider() }
                        CleanupReviewRow(item: item)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: CleanupConfirmationLayout.detailsMaxHeight)
            if stage == .working {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(tr("Usuwam…")).font(.wega(.callout)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func confirm(_ stage: CleanupReviewStage) {
        submitted = true
        if case .inUse = stage { onResume() } else { onConfirm() }
    }

    private func cancel(_ stage: CleanupReviewStage) {
        guard case .inUse = stage else { return onClose() }
        submitted = true
        onCancelPaused()
    }
}

/// One reviewed item: a family row with its `~` path and size, then the reason, the takeover
/// warning, the exact action, the risk, the effect and the processes seen during the scan. The
/// takeover and a high risk are the only red lines.
private struct CleanupReviewRow: View {
    let item: CleanupReviewItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WegaFamilyRow(icon: item.icon, title: item.name, detail: item.paths.first ?? "", value: item.sizeText)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(item.paths.dropFirst(), id: \.self) { path in
                    Text(path).font(.wega(.subheadline, monospaced: true)).textSelection(.enabled)
                }
                field(tr("Powód")) { Text(item.reason).font(.wega(.callout)) }
                if let takeover = item.takeover {
                    Label(takeover, systemImage: "exclamationmark.triangle.fill")
                        .font(.wega(.callout, weight: .semibold))
                        .foregroundStyle(Color.wegaDanger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                field(tr("Działanie")) {
                    Text(item.action)
                        .font(.wega(.callout, monospaced: true))
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.wegaRecessedSurface, in: RoundedRectangle(cornerRadius: 7))
                }
                Text(item.risk)
                    .font(.wega(.callout, weight: .semibold))
                    .foregroundStyle(item.isHighRisk ? Color.wegaDanger : Color.secondary)
                if let effect = item.effect {
                    Text(effect).font(.wega(.callout)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !item.processes.isEmpty {
                    field(tr("Używane podczas skanu przez")) { CleanupProcessLines(lines: item.processes) }
                }
            }
            .padding(.leading, 12)
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.wega(.subheadline, weight: .semibold))
                .foregroundStyle(.tertiary)
            content()
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum CleanupConfirmationLayout {
    /// The reviewed items scroll beyond this height.
    static let detailsMaxHeight: CGFloat = 300
    /// The processes the remover found scroll beyond this height inside the acknowledgement.
    static let acknowledgedProcessesMaxHeight: CGFloat = 120
    /// A process line shows at most this many lines; the whole line is in its help tag.
    static let processLineLimit = 3
}

/// Name, PID and arguments of each process, a few lines each. Arguments can be long, so a line is
/// cut short on screen; the whole line stays selectable and is shown as its help tag.
struct CleanupProcessLines: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(lines.indices, id: \.self) { index in
                Text(lines[index])
                    .font(.wega(.subheadline, monospaced: true))
                    .lineLimit(CleanupConfirmationLayout.processLineLimit)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
                    .help(lines[index])
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The second confirmation for an item running processes use: the processes, in a list that
/// scrolls when long, and the toggle the confirm button waits for, which always stays visible.
struct CleanupInUseAcknowledgement: View {
    let processes: [CleanupProcess]
    @Binding var acknowledged: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Ten element jest teraz używany przez:"))
                .font(.wega(.callout, weight: .semibold))
                .foregroundStyle(Color.wegaDanger)
            ScrollView {
                CleanupProcessLines(lines: processes.map(CleanupPresentation.processLine))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: CleanupConfirmationLayout.acknowledgedProcessesMaxHeight)
            Toggle(tr("Rozumiem, że te procesy mogą przestać działać poprawnie. Usuń mimo to."), isOn: $acknowledged)
                .toggleStyle(.checkbox)
                .font(.wega(.callout))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.wegaDanger.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}
