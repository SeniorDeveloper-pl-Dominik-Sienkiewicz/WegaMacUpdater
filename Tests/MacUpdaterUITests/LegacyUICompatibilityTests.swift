import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Compatibility with the previous UI")
struct LegacyUICompatibilityTests {
    // Persisted fields and key spellings are based on revision eac8f75.
    @Test(arguments: ["updates.all", "updates.apps", "updates.cli", "updates.security", "migration",
                      "inventory", "rollback", "uninstall", "cleanup", "logs"])
    func previousSidebarDestinationsKeepTheirSavedIdentity(raw: String) throws {
        let (defaults, teardown) = TestDefaults.isolated("legacy-sidebar")
        defer { teardown() }
        defaults.set(raw, forKey: "wega.sidebarSelection")
        let restored = try #require(defaults.string(forKey: SidebarSelection.storageKey).flatMap(SidebarSelection.init(rawValue:)))
        #expect(restored.rawValue == raw)
    }

    @MainActor
    @Test(arguments: [false, true])
    func policiesAndDisabledScheduleCannotCreateUnattendedConsent(hadConsent: Bool) throws {
        let (defaults, teardown) = TestDefaults.isolated("legacy-automation")
        defer { teardown() }
        let rules = Data("""
        [{"key":"c:editor","displayName":"Editor","policy":{"pinned":{"version":"1.0"}}},
         {"key":"c:browser","displayName":"Browser","policy":{"ignored":{}}},
         {"key":"c:player","displayName":"Player","policy":{"skipped":{"version":"2.0"}}}]
        """.utf8)
        defaults.set(rules, forKey: "wega.updatePolicies")
        defaults.set("off", forKey: "wega.menubar.interval")
        defaults.set("declined", forKey: "wega.notifications.inAppAnswer")
        if hadConsent {
            defaults.set(Data("[{\"token\":\"editor\",\"grantedAt\":1000}]".utf8), forKey: "wega.backgroundUpdate.consents.v2")
        }
        let agent = MenuBarAgent(defaults: defaults)
        let policies = UpdatePolicyStore(defaults: defaults)
        let consent = BackgroundUpdateOptInStore(defaults: defaults)
        #expect(agent.interval == .off)
        #expect(agent.nextScheduledCheck(now: Date(timeIntervalSince1970: 1_000_000)) == nil)
        #expect(!agent.notificationsEnabledByUser)
        #expect(policies.policy(for: "c:editor") == .pinned(version: "1.0"))
        #expect(policies.policy(for: "c:browser") == .ignored)
        #expect(policies.policy(for: "c:player") == .skipped(version: "2.0"))
        #expect(UpdatePlanner.isSuppressed(key: "c:editor", availableVersion: "2.0", policies: policies.policiesMap))
        #expect(consent.tokens == (hadConsent ? ["editor"] : []))
        if hadConsent {
            #expect(consent.consents.first?.grantedAt == Date(timeIntervalSinceReferenceDate: 1000))
        }
        policies.remove(key: "c:editor")
        #expect(BackgroundUpdateOptInStore(defaults: defaults).tokens == consent.tokens)
        let persisted = try #require(defaults.data(forKey: "wega.updatePolicies"))
        let previousEntries = try JSONDecoder().decode([UpdatePolicyEntry].self, from: persisted)
        #expect(Set(previousEntries.map(\.key)) == ["c:browser", "c:player"])
    }

    @Test func appendingHistoryPreservesOldRunsAndThePreviousReaderCanDecodeIt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("history.json")
        let legacy = Data("""
        [{"finishedAt":"2026-03-10T12:12:00Z","trigger":"manual","needsAppManagementPermission":false,
          "items":[{"kind":"cask","name":"editor","phase":"succeeded","upgraded":true,"rolledBack":false,
                    "publisherChanged":false}]}]
        """.utf8)
        try legacy.write(to: file)
        let journal = UpdateRunJournal(fileURL: file)
        let old = try #require(journal.entries().first)
        let oldItem = try #require(old.items.first)
        #expect(oldItem.operationID == nil)
        #expect(oldItem.installedVersion == nil)
        let entry = UpdateJournalEntry(finishedAt: old.finishedAt.addingTimeInterval(60), trigger: .background, items: [
            .init(name: "editor", kind: "cask", phase: .succeeded, upgraded: true, rolledBack: false,
                  publisherChanged: false, previousVersion: "2.0", installedVersion: "3.0", operationID: UUID())
        ])
        journal.record(entry)
        #expect(journal.entries() == [old, entry])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let before = try decoder.decode([PreviousRun].self, from: legacy)
        let after = try decoder.decode([PreviousRun].self, from: Data(contentsOf: file))
        #expect(after.count == 2)
        #expect(after.first == before.first)
        #expect(after.last?.items.first?.name == "editor")
        #expect(after.last?.items.first?.upgraded == true)
    }

    @Test func previousSnapshotsAndInterruptedOperationsRemainAvailableAfterReload() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let time = Date(timeIntervalSince1970: 1_785_000_000)
        let store = UpdateOperationStore(rootDirectory: root)
        let committed = try writePreviousOperation(store: store, token: "editor", phases: [.planned, .snapshotted, .installing,
                                                                                          .verified, .committed], at: time)
        let interrupted = try writePreviousOperation(store: store, token: "browser", phases: [.planned, .snapshotted, .installing],
                                                     at: time)
        let reloaded = UpdateOperationStore(rootDirectory: root)
        let operations = reloaded.operations()
        #expect(Set(operations.map(\.id)) == [committed.id, interrupted.id])
        let pending = try #require(operations.first(where: { $0.id == interrupted.id }))
        let item = try #require(pending.items.first)
        #expect(item.committedVersion == nil)
        #expect(!pending.isFinished)
        #expect(UpdateOperationRecoveryPlan.action(for: item.phase) == .probeInstalledApp)
        let offers = reloaded.undoableUpdates(now: time)
        #expect(offers.map(\.operationID) == [committed.id])
        #expect(offers.first?.restoredVersion == "1.0")
        _ = reloaded.pruneExpired(now: time)
        #expect(Set(reloaded.operations().map(\.id)) == [committed.id, interrupted.id])
        let resumed = try #require(reloaded.resumeSession(operationID: interrupted.id))
        resumed.markCommitted(token: item.token, now: time.addingTimeInterval(1))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = reloaded.operationDirectory(id: interrupted.id).appendingPathComponent("operation.json")
        let oldReader = try decoder.decode(PreviousOperation.self, from: Data(contentsOf: file))
        #expect(oldReader.id == interrupted.id)
        #expect(oldReader.items.first?.phase == .committed)
        #expect(oldReader.items.first?.snapshotName == "browser.app")
        #expect(reloaded.operations().first(where: { $0.id == interrupted.id })?.items.first?.committedVersion == "2.0")
        for operation in [committed, interrupted] {
            let item = try #require(operation.items.first)
            let snapshot = try #require(item.snapshotName)
            #expect(FileManager.default.fileExists(atPath: reloaded.snapshotURL(operationID: operation.id, name: snapshot).path))
        }
    }

    private func writePreviousOperation(store: UpdateOperationStore, token: String, phases: [UpdateOperationPhase],
                                        at date: Date) throws -> PreviousOperation {
        let id = UUID()
        let directory = store.operationDirectory(id: id)
        let installed = directory.appendingPathComponent("installed.app")
        let snapshot = store.snapshotURL(operationID: id, name: "\(token).app")
        for (url, version) in [(installed, "2.0"), (snapshot, "1.0")] {
            let contents = url.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist = ["CFBundleIdentifier": "org.demo.\(token)", "CFBundleShortVersionString": version]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
        }
        let item = PreviousOperation.Item(token: token, appPath: installed.path, bundleIdentifier: "org.demo.\(token)",
                                          preUpgradeVersion: "1.0", snapshotName: "\(token).app", phase: phases.last ?? .planned,
                                          rolledBackByUser: false, recoveryAttempts: 0,
                                          history: phases.map { .init(phase: $0, at: date) })
        let operation = PreviousOperation(id: id, startedAt: date, trigger: .manual, items: [item], persistenceVersion: 1)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(operation).write(to: directory.appendingPathComponent("operation.json"))
        return operation
    }
}

private struct PreviousRun: Decodable, Equatable {
    struct Item: Decodable, Equatable {
        let name: String
        let kind: String
        let phase: UpdateJournalItem.Phase
        let upgraded: Bool
        let rolledBack: Bool
        let publisherChanged: Bool
    }

    let finishedAt: Date
    let trigger: UpdateJournalEntry.Trigger
    let items: [Item]
    let needsAppManagementPermission: Bool
}

private struct PreviousOperation: Codable {
    struct Item: Codable {
        let token: String
        let appPath: String
        let bundleIdentifier: String?
        let preUpgradeVersion: String?
        let snapshotName: String?
        let phase: UpdateOperationPhase
        let rolledBackByUser: Bool
        let recoveryAttempts: Int
        let history: [UpdateOperationPhaseEntry]
    }

    let id: UUID
    let startedAt: Date
    let trigger: UpdateOperationTrigger
    let items: [Item]
    let persistenceVersion: Int?
}
