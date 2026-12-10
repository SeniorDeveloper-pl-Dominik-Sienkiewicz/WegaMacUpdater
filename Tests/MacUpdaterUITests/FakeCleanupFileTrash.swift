import Foundation
import MacUpdaterCore
import Synchronization
@testable import WegaMacUpdater

/// File-page scan and trash for `CleanupFileReviewStore`: lists the files it was given, records
/// every trash in order with the coordinator's write label at that moment, and throws on demand.
final class FakeCleanupFileTrash: CleanupFileOperations {
    private struct State {
        var listed: [ReviewedCleanupFile]
        var events: [String] = []
        var writeLabels: [String?] = []
        var scans = 0
    }

    private let state: Mutex<State>
    private let coordinator: OperationCoordinator
    private let failures: [String: any Error]
    private let beforeTrash: @Sendable (FakeCleanupFileTrash, ReviewedCleanupFile) async -> Void

    init(files: [ReviewedCleanupFile], coordinator: OperationCoordinator, failing failures: [String: any Error] = [:],
         beforeTrash: @escaping @Sendable (FakeCleanupFileTrash, ReviewedCleanupFile) async -> Void = { _, _ in }) {
        self.state = Mutex(State(listed: files))
        self.coordinator = coordinator
        self.failures = failures
        self.beforeTrash = beforeTrash
    }

    /// Trashed names and anything `record(_:)` added, in the order they happened.
    var events: [String] { state.withLock(\.events) }
    var writeLabels: [String?] { state.withLock(\.writeLabels) }
    var scanCount: Int { state.withLock(\.scans) }

    func record(_ event: String) {
        state.withLock { $0.events.append(event) }
    }

    func scan(_ request: CleanupFileRequest) async throws -> [ReviewedCleanupFile] {
        state.withLock {
            $0.scans += 1
            return $0.listed
        }
    }

    func trash(_ file: ReviewedCleanupFile) async throws {
        let write = await coordinator.snapshot().activeWrite
        await beforeTrash(self, file)
        state.withLock {
            $0.writeLabels.append(write)
            $0.events.append(file.name)
        }
        if let failure = failures[file.name] { throw failure }
        state.withLock { $0.listed.removeAll { $0.id == file.id } }
    }
}
