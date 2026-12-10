import Foundation
@testable import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Moving several reviewed files to the Trash at once") @MainActor
struct CleanupFileReviewBatchTrashTests {
    private struct Fixture {
        let root: URL
        let files: [ReviewedCleanupFile]

        init(names: [String]) async throws {
            root = URL(filePath: "/private/tmp", directoryHint: .isDirectory)
                .appending(component: "wega-batch-trash-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            for name in names {
                try Data([1]).write(to: root.appending(component: name, directoryHint: .notDirectory))
            }
            let scan = try await OldInstallerScanner().scan(directory: root, age: .all)
            let byName = Dictionary(uniqueKeysWithValues: scan.installers.map { ($0.name, ReviewedCleanupFile.installer($0, scan)) })
            files = try names.map { try #require(byName[$0]) }
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    private func scannedStore(_ fake: FakeCleanupFileTrash, coordinator: OperationCoordinator, folder: URL) async
        -> CleanupFileReviewStore {
        let store = CleanupFileReviewStore(coordinator: coordinator, operations: fake)
        store.scan(.installers(folder, .all))
        await store.task?.value
        return store
    }

    @Test func trashesTheSelectedFilesInOrderEachUnderItsOwnWriteLease() async throws {
        let fixture = try await Fixture(names: ["A.dmg", "B.dmg", "C.dmg"]); defer { fixture.remove() }
        let coordinator = OperationCoordinator()
        let fake = FakeCleanupFileTrash(files: fixture.files, coordinator: coordinator) { [coordinator] fake, file in
            guard file.name == "A.dmg" else { return }
            Task { await coordinator.withWrite(label: "probe") { fake.record("probe") } }
            while await coordinator.snapshot().queuedWrites == 0 { await Task.yield() }
        }
        let store = await scannedStore(fake, coordinator: coordinator, folder: fixture.root)

        store.trashBatch([fixture.files[0], fixture.files[1], fixture.files[2]])
        await store.task?.value

        #expect(fake.events == ["A.dmg", "probe", "B.dmg", "C.dmg"])
        #expect(fake.writeLabels == Array(repeating: "cleanup.fileReview.trash", count: 3))
        #expect(store.batchResult == .completed(trashed: 3))
        #expect(store.files?.isEmpty == true && store.phase == .idle)
    }

    @Test func stopsAtTheFirstErrorNamingTheItemAndShowsWhatIsLeft() async throws {
        let fixture = try await Fixture(names: ["A.dmg", "B.dmg", "C.dmg"]); defer { fixture.remove() }
        let coordinator = OperationCoordinator()
        let fake = FakeCleanupFileTrash(files: fixture.files, coordinator: coordinator,
                                        failing: ["B.dmg": OldInstallerError.itemChanged])
        let store = await scannedStore(fake, coordinator: coordinator, folder: fixture.root)

        store.trashBatch(fixture.files)
        await store.task?.value

        #expect(fake.events == ["A.dmg", "B.dmg"])
        let message = tr("Nie udało się przenieść pozycji do Kosza. Sprawdź aktualny wynik skanu.")
        #expect(store.batchResult == .stopped(trashed: 1, at: CleanupFileBatchStop(name: "B.dmg", message: message)))
        #expect(store.files?.map(\.name) == ["B.dmg", "C.dmg"])
        #expect(store.phase == .idle)
    }

    @Test func mapsThePendingInstallationLeaseErrorToItsExistingMessage() async throws {
        let fixture = try await Fixture(names: ["A.dmg", "B.dmg"]); defer { fixture.remove() }
        let marker = fixture.root.appending(component: "pending-helper-installation.json", directoryHint: .notDirectory)
        let pending = PendingHelperInstallationStore(fileURL: marker)
        let coordinator = OperationCoordinator(pendingInstallationStore: pending)
        let fake = FakeCleanupFileTrash(files: fixture.files, coordinator: coordinator)
        let store = await scannedStore(fake, coordinator: coordinator, folder: fixture.root)
        try Data("{}".utf8).write(to: marker)

        store.trashBatch(fixture.files)
        await store.task?.value

        #expect(fake.events.isEmpty)
        let message = tr("Zakończ oczekującą instalację przed przeniesieniem pliku do Kosza.")
        #expect(store.batchResult == .stopped(trashed: 0, at: CleanupFileBatchStop(name: "A.dmg", message: message)))
    }

    @Test func refusesABatchWhileBusyOrWithAFileItCannotTrashOrNoLongerLists() async throws {
        let fixture = try await Fixture(names: ["A.dmg", "B.dmg"]); defer { fixture.remove() }
        let elsewhere = try await Fixture(names: ["Gone.dmg"]); defer { elsewhere.remove() }
        let archive = try await Self.xcodeArchive(); defer { try? FileManager.default.removeItem(at: archive.home) }
        #expect(!archive.file.canTrash)
        let coordinator = OperationCoordinator()
        let fake = FakeCleanupFileTrash(files: fixture.files + [archive.file], coordinator: coordinator)
        let store = await scannedStore(fake, coordinator: coordinator, folder: fixture.root)

        store.trashBatch([fixture.files[0], archive.file])
        store.trashBatch([fixture.files[0], elsewhere.files[0]])
        store.scan(.installers(fixture.root, .all))
        store.trashBatch([fixture.files[0]])
        await store.task?.value

        #expect(fake.events.isEmpty)
        #expect(fake.scanCount == 2)
        #expect(store.batchResult == nil && store.phase == .idle)
    }

    @Test func rescansExactlyOncePerBatchWhetherItCompletesOrStops() async throws {
        let fixture = try await Fixture(names: ["A.dmg", "B.dmg", "C.dmg"]); defer { fixture.remove() }
        let coordinator = OperationCoordinator()
        let fake = FakeCleanupFileTrash(files: fixture.files, coordinator: coordinator,
                                        failing: ["C.dmg": OldInstallerError.trashFailed])
        let store = await scannedStore(fake, coordinator: coordinator, folder: fixture.root)

        store.trashBatch([fixture.files[0], fixture.files[1]])
        await store.task?.value
        #expect(fake.scanCount == 2)
        #expect(store.batchResult?.trashedCount == 2)

        store.trashBatch([fixture.files[2]])
        await store.task?.value
        #expect(fake.scanCount == 3)
        #expect(store.batchResult?.trashedCount == 0)
    }

    @Test func aBatchLeavesTheSingleFileMovedNameUnchangedAndCountsWhatItTrashed() async throws {
        let fixture = try await Fixture(names: ["A.dmg", "B.dmg", "C.dmg"]); defer { fixture.remove() }
        let coordinator = OperationCoordinator()
        let fake = FakeCleanupFileTrash(files: fixture.files, coordinator: coordinator)
        let store = await scannedStore(fake, coordinator: coordinator, folder: fixture.root)
        store.moveToTrash(fixture.files[0])
        await store.task?.value
        #expect(store.movedName == "A.dmg" && store.batchResult == nil)

        store.trashBatch([fixture.files[1], fixture.files[2]])
        await store.task?.value

        #expect(store.movedName == "A.dmg")
        #expect(store.batchResult == .completed(trashed: 2))
        #expect(store.batchResult?.trashedCount == 2)
    }

    private static func xcodeArchive() async throws -> (home: URL, file: ReviewedCleanupFile) {
        let home = URL(filePath: "/private/tmp", directoryHint: .isDirectory)
            .appending(component: "wega-batch-xcode-\(UUID().uuidString)", directoryHint: .isDirectory)
        let archive = home.appending(path: "Library/Developer/Xcode/Archives/Wega.xcarchive", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        let items = try await XcodeCleanup(home: home, now: { .now }, trash: { _ in }).scan()
        return (home, .xcode(try #require(items.first)))
    }
}
