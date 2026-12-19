import Foundation
import Testing
@testable import MacUpdaterCore

struct UndoRevalidationTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aMissingLatestBackupNeverExposesAnOlderStep() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let older = try fixture.upgrade(to: "2", at: start)
        let now = start.addingTimeInterval(60)
        let latest = try fixture.upgrade(to: "3", at: now)
        #expect(!fixture.store.isCurrentUndo(older, now: now))
        #expect(fixture.store.isCurrentUndo(latest, now: now))
        try FileManager.default.removeItem(at: fixture.snapshot(for: latest))
        #expect(fixture.store.undoableUpdates(now: now).isEmpty)
        #expect(!fixture.store.isCurrentUndo(latest, now: now))
        fixture.store.pruneExpired(now: now)
        #expect(fixture.store.undoableUpdates(now: now).isEmpty)
        fixture.store.pruneExpired(now: latest.expiresAt.addingTimeInterval(1))
        #expect(fixture.store.operations().isEmpty)
    }

    @Test func theJournalClockAndTheCurrentInstallationDecideAtConfirmation() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let offer = try fixture.upgrade(to: "2", at: start)
        #expect(fixture.store.isCurrentUndo(offer, now: offer.expiresAt))
        #expect(!fixture.store.isCurrentUndo(offer, now: offer.expiresAt.addingTimeInterval(0.01)))
        try fixture.install(version: "3")
        #expect(!fixture.store.isCurrentUndo(offer, now: start))
        try fixture.install(version: "2", identifier: "other.bundle")
        #expect(!fixture.store.isCurrentUndo(offer, now: start))
        try fixture.install(version: "2")
        #expect(fixture.store.isCurrentUndo(offer, now: start))
        try fixture.install(version: "1", identifier: "other.bundle", at: fixture.snapshot(for: offer))
        #expect(!fixture.store.isCurrentUndo(offer, now: start))
    }

    @Test func onlyThePreviousMatchingStepCanFollowAnUndo() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let older = try fixture.upgrade(to: "2", at: start)
        let now = start.addingTimeInterval(60)
        let newer = try fixture.upgrade(to: "3", at: now)
        fixture.store.markUndoneByUser(operationID: newer.operationID, token: newer.token, now: now)
        #expect(!fixture.store.isCurrentUndo(newer, now: now))
        #expect(!fixture.store.isCurrentUndo(older, now: now))
        try fixture.install(version: "2")
        #expect(fixture.store.isCurrentUndo(older, now: now))
    }

    @Test func aMissingInstallationIdentifierCannotProduceAnActionableCopy() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.install(version: "1", identifier: "")
        let session = fixture.store.begin(trigger: .manual, now: start)
        session.recordPlanned(tokens: ["example"], appPaths: ["example": fixture.app], now: start)
        try FileManager.default.createDirectory(at: session.snapshotsDirectory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture.app, to: session.snapshotsDirectory.appendingPathComponent("example.app"))
        session.recordSnapshotted(token: "example", snapshotName: "example.app", now: start)
        session.recordInstalling(now: start)
        session.recordVerdict(token: "example", verdict: .healthy, now: start)
        #expect(fixture.store.undoableUpdates(now: start).isEmpty)
    }

    private struct Fixture {
        let root: URL
        let app: URL
        let store: UpdateOperationStore

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            app = root.appendingPathComponent("Example.app")
            store = UpdateOperationStore(rootDirectory: root.appendingPathComponent("journal"))
            try install(version: "1")
        }

        func remove() { try? FileManager.default.removeItem(at: root) }

        func install(version: String, identifier: String = "test.example", at url: URL? = nil) throws {
            let contents = (url ?? app).appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
        }

        func snapshot(for offer: UndoableUpdate) -> URL {
            store.snapshotURL(operationID: offer.operationID, name: "example.app")
        }

        func upgrade(to version: String, at now: Date) throws -> UndoableUpdate {
            let session = store.begin(trigger: .manual, now: now)
            session.recordPlanned(tokens: ["example"], appPaths: ["example": app], now: now)
            try FileManager.default.createDirectory(at: session.snapshotsDirectory, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: app, to: session.snapshotsDirectory.appendingPathComponent("example.app"))
            session.recordSnapshotted(token: "example", snapshotName: "example.app", now: now)
            session.recordInstalling(now: now)
            try install(version: version)
            session.recordVerdict(token: "example", verdict: .healthy, now: now)
            return try #require(store.undoableUpdates(now: now).first)
        }
    }
}
