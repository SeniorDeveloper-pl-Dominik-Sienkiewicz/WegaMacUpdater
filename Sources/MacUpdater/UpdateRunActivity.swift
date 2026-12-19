import Foundation
import MacUpdaterCore

/// The run board is the authority on which operations overlapped. A brew batch can report
/// download attribution, but its participating packages cannot be assigned individual states
/// by that single process's progress stream.
struct UpdateRunActivity {
    enum Phase: Equatable {
        case preparing, downloading, installing, validating, rollingBack, checkingResult, stopping, settling

        var title: String {
            switch self {
            case .preparing: return tr("Przygotowuję kopie zapasowe…")
            case .downloading: return tr("Pobieranie zgłoszone przez Homebrew")
            case .installing: return tr("Trwają instalacje")
            case .validating: return tr("Oczekuję na potwierdzenie instalacji")
            case .rollingBack: return tr("Przywracam poprzednie wersje")
            case .checkingResult: return tr("Sprawdzam rzeczywiste wersje po aktualizacji")
            case .stopping: return tr("Kończę rozpoczęte instalacje, nowych nie zaczynam")
            case .settling: return tr("Rozliczam wyniki aktualizacji")
            }
        }
    }

    let board: UpdateRunBoard
    let progress: UpgradeProgress?
    let isStopping: Bool
    let isCheckingResult: Bool

    private func status(for item: OutdatedItem) -> UpdateRunRowStatus? {
        switch item.kind {
        case .formula: return board.lanes[.formulae]
        case .appStore: return board.lanes[.appStore]
        case .cask, .npm: return board.rows[item.key]
        }
    }

    private func items(with status: UpdateRunRowStatus) -> [OutdatedItem] {
        board.items.filter { self.status(for: $0) == status }
    }

    var activeItems: [OutdatedItem] {
        isCheckingResult ? [] : items(with: .installing).filter { !board.rollingBack.contains($0.key) }
    }

    var checkingItems: [OutdatedItem] { items(with: .installedChecking).filter { !board.rollingBack.contains($0.key) } }

    var rollingBackItems: [OutdatedItem] { board.items.filter { board.rollingBack.contains($0.key) } }

    var waitingCount: Int { isStopping ? 0 : items(with: .waiting).count }
    var notStartedCount: Int {
        items(with: .notStarted).count + (isStopping ? items(with: .waiting).count : 0)
    }
    var heldCount: Int { items(with: .heldForPassword).count }
    var failedCount: Int { items(with: .failed).count }
    var completedCount: Int { progress?.completedUnits ?? 0 }
    var totalCount: Int { progress?.totalUnits ?? board.planned.count }

    private var formulaDownloadReported: Bool {
        guard board.lanes[.formulae] == .installing, case .downloading? = progress?.stage else { return false }
        return !isCheckingResult
    }

    var knownDownloadToken: String? {
        guard formulaDownloadReported, case .downloading(let token)? = progress?.stage else { return nil }
        return token
    }

    var phase: Phase {
        if isCheckingResult { return .checkingResult }
        if !rollingBackItems.isEmpty { return .rollingBack }
        if isStopping { return .stopping }
        if formulaDownloadReported { return .downloading }
        if !activeItems.isEmpty { return .installing }
        if !checkingItems.isEmpty { return .validating }
        if progress?.stage == .preparing || progress == nil { return .preparing }
        return .settling
    }
}
