import Foundation
import MacUpdaterCore

enum CleanupFileRequest: Sendable {
    case installers(URL, OldInstallerAge)
    case xcode
}

enum ReviewedCleanupFile: Identifiable, Sendable {
    case installer(OldInstaller, OldInstallerScan)
    case xcode(XcodeCleanupItem)

    var id: URL {
        switch self {
        case let .installer(item, scan): scan.directory.appending(component: item.name, directoryHint: .notDirectory)
        case .xcode(let item): item.url
        }
    }

    var name: String {
        switch self {
        case .installer(let item, _): item.name
        case .xcode(let item): item.name
        }
    }

    var bytes: Int64? {
        switch self {
        case .installer(let item, _): item.size
        case .xcode(let item): item.sizeBytes
        }
    }

    var modified: Date {
        switch self {
        case .installer(let item, _): item.modifiedAt
        case .xcode(let item): item.lastModified
        }
    }

    var canTrash: Bool {
        switch self {
        case .installer: true
        case .xcode(let item): item.kind == .derivedData && item.canTrash
        }
    }
}

enum CleanupFileOrder: Hashable {
    case largest, oldest

    func visibleFiles(_ files: [ReviewedCleanupFile], search: String) -> [ReviewedCleanupFile] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return files.filter {
            query.isEmpty || $0.name.localizedStandardContains(query) || $0.id.lastPathComponent.localizedStandardContains(query)
        }.sorted(by: precedes)
    }

    func precedes(_ left: ReviewedCleanupFile, _ right: ReviewedCleanupFile) -> Bool {
        switch self {
        case .largest where left.bytes != right.bytes: return (left.bytes ?? -1) > (right.bytes ?? -1)
        case .oldest where left.modified != right.modified: return left.modified < right.modified
        default: return left.id.path < right.id.path
        }
    }
}

/// The file pages' scan and trash, behind one seam so tests can drive the store without touching
/// real installers or DerivedData.
protocol CleanupFileOperations: Sendable {
    func scan(_ request: CleanupFileRequest) async throws -> [ReviewedCleanupFile]
    func trash(_ file: ReviewedCleanupFile) async throws
}

struct LiveCleanupFileOperations: CleanupFileOperations {
    private let installers = OldInstallerScanner()
    private let xcode = XcodeCleanup()

    func scan(_ request: CleanupFileRequest) async throws -> [ReviewedCleanupFile] {
        switch request {
        case let .installers(directory, age):
            let scan = try await installers.scan(directory: directory, age: age)
            return scan.installers.map { ReviewedCleanupFile.installer($0, scan) }
        case .xcode:
            return try await xcode.scan().map(ReviewedCleanupFile.xcode)
        }
    }

    func trash(_ file: ReviewedCleanupFile) async throws {
        switch file {
        case let .installer(item, scan): try await installers.trash(item, from: scan)
        case .xcode(let item): try await xcode.trash(item)
        }
    }
}

@MainActor
final class CleanupFileReviewStore: ObservableObject {
    enum Phase { case idle, scanning, removing }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var files: [ReviewedCleanupFile]?
    @Published private(set) var error: String?
    @Published private(set) var movedName: String?
    @Published private(set) var batchResult: CleanupFileBatchResult?
    @Published private(set) var scanCancelled = false
    @Published var allInstallerAges = false
    @Published private(set) var loadingRuntimes = false
    @Published private(set) var runtimeReport: SimulatorRuntimeReport?

    var installerFolder: URL? {
        guard case let .installers(folder, _)? = request else { return nil }
        return folder
    }

    private let operations: any CleanupFileOperations
    private let loadRuntimes: @Sendable () async -> SimulatorRuntimeReport
    private let coordinator: OperationCoordinator
    private var request: CleanupFileRequest?
    private(set) var task: Task<Void, Never>?

    init(coordinator: OperationCoordinator = .shared,
         operations: any CleanupFileOperations = LiveCleanupFileOperations(),
         loadRuntimes: @escaping @Sendable () async -> SimulatorRuntimeReport = { await SimulatorRuntimeInventory().read() }) {
        self.coordinator = coordinator
        self.operations = operations
        self.loadRuntimes = loadRuntimes
    }

    func refreshRuntimes() async {
        guard !loadingRuntimes else { return }
        loadingRuntimes = true
        runtimeReport = await loadRuntimes()
        loadingRuntimes = false
    }

    func scan(_ request: CleanupFileRequest) {
        guard phase == .idle else { return }
        self.request = request
        scanCancelled = false
        files = nil
        movedName = nil
        batchResult = nil
        error = nil
        phase = .scanning
        task = Task {
            await read(request)
            endOperation()
        }
    }

    func cancelScan() {
        if phase == .scanning { task?.cancel() }
    }

    func moveToTrash(_ file: ReviewedCleanupFile) {
        guard phase == .idle, file.canTrash, let request, files?.contains(where: { $0.id == file.id }) == true else { return }
        phase = .removing
        movedName = nil
        batchResult = nil
        error = nil
        task = Task {
            do {
                try await batchTrash.trash(file)
                movedName = file.name
            } catch {
                self.error = CleanupFileBatchTrash.failureMessage(for: error)
            }
            await rescan(request)
        }
    }

    /// Moves `batch` to the Trash in the given order, each file under its own write lease, and
    /// rescans once. Starts only when idle and every file passes `moveToTrash`'s checks.
    /// Leaves `movedName` alone: it names a single moved file only.
    func trashBatch(_ batch: [ReviewedCleanupFile]) {
        guard phase == .idle, !batch.isEmpty, let request, let files else { return }
        let listed = Set(files.map(\.id))
        guard batch.allSatisfy({ $0.canTrash && listed.contains($0.id) }) else { return }
        phase = .removing
        batchResult = nil
        error = nil
        task = Task {
            batchResult = await batchTrash.run(batch)
            await rescan(request)
        }
    }

    private var batchTrash: CleanupFileBatchTrash {
        CleanupFileBatchTrash(coordinator: coordinator, operations: operations)
    }

    private func rescan(_ request: CleanupFileRequest) async {
        files = nil
        phase = .scanning
        await read(request)
        endOperation()
    }

    private func read(_ request: CleanupFileRequest) async {
        do {
            let result = try await coordinator.withRead(label: "cleanup.fileReview.scan") { [operations] in
                try await operations.scan(request)
            }
            try Task.checkCancellation()
            files = result
        } catch is CancellationError {
            scanCancelled = true
        } catch {
            let message = tr("Nie udało się odczytać plików. Sprawdź dostęp do folderu i ponów skan.")
            self.error = [self.error, message].compactMap { $0 }.joined(separator: " ")
        }
    }

    private func endOperation() {
        phase = .idle
        task = nil
    }
}
