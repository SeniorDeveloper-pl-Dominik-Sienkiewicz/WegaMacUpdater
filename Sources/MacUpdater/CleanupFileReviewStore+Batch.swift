import Foundation
import MacUpdaterCore

/// The file a batch stopped at and the calm message for why, without an item slot: the view wraps
/// the name around it.
struct CleanupFileBatchStop: Equatable, Sendable {
    let name: String
    let message: String
}

enum CleanupFileBatchResult: Equatable, Sendable {
    case completed(trashed: Int)
    case stopped(trashed: Int, at: CleanupFileBatchStop)

    var trashedCount: Int {
        switch self {
        case .completed(let trashed), .stopped(let trashed, _): trashed
        }
    }
}

/// Moves reviewed files to the Trash, each under its own write lease, so a pending installation or
/// another writer can step in between files.
struct CleanupFileBatchTrash: Sendable {
    let coordinator: OperationCoordinator
    let operations: any CleanupFileOperations
    let home = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)

    func trash(_ file: ReviewedCleanupFile) async throws {
        try await coordinator.withWrite(label: "cleanup.fileReview.trash") { [operations] in
            try await operations.trash(file)
        }
    }

    /// Trashes `files` in order and stops at the first failure, logging it once with a `~` path.
    func run(_ files: [ReviewedCleanupFile]) async -> CleanupFileBatchResult {
        for (index, file) in files.enumerated() {
            do {
                try await trash(file)
            } catch {
                let path = CleanupReportRenderer.tildePath(file.id.path, home: home)
                WegaLog.warning(.app, "Porządki: przenoszenie do Kosza zatrzymane na \(path) (\(type(of: error))).")
                return .stopped(trashed: index, at: CleanupFileBatchStop(name: file.name, message: Self.failureMessage(for: error)))
            }
        }
        return .completed(trashed: files.count)
    }

    static func failureMessage(for error: any Error) -> String {
        if (error as? OperationCoordinator.LeaseError) == .externalInstallationPending {
            return tr("Zakończ oczekującą instalację przed przeniesieniem pliku do Kosza.")
        }
        return tr("Nie udało się przenieść pozycji do Kosza. Sprawdź aktualny wynik skanu.")
    }
}
