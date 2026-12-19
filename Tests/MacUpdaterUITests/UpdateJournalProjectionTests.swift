import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Versions and operation references in update history")
struct UpdateJournalProjectionTests {
    private let path = URL(fileURLWithPath: "/Demo/Editor.app")
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func summary(_ targets: [OutdatedItem], verdict: ItemUpdateVerdict) -> UpdateRunSummary {
        let items = targets.map {
            ItemUpdateOutcome(key: $0.key, name: $0.name, kind: $0.kind, verdict: verdict)
        }
        return .init(items: items, diagnostics: [], needsSudoPassword: false)
    }

    @Test func aTargetIsNotAnInstalledVersionAndAReplacementHasItsOwnOperation() {
        let targets = [
            OutdatedItem(key: "m:/Demo/Editor.app", name: "editor", from: "1", to: "2", kind: .cask),
            OutdatedItem(key: "f:tool", name: "tool", from: "3", to: "4", kind: .formula)
        ]
        let operation = UUID()
        let run = summary(targets, verdict: .succeeded)
        let report = UpdateRunReport.make(planned: targets, summary: run, finishedAt: date,
                                          caskOperationID: UUID(), caskAppPaths: ["editor": path],
                                          replacementOperations: [targets[0].key: operation],
                                          stillOutdatedKeys: [], confirmed: true)
        let entry = UpdateJournalProjection.manual(run, report: report) { $0 == path ? "2.1" : nil }
        #expect(entry.items.map(\.previousVersion) == ["1", "3"])
        #expect(entry.items.map(\.installedVersion) == ["2.1", nil])
        #expect(entry.items.map(\.operationID) == [operation, nil])
        #expect(entry.finishedAt == date)
    }

    @Test func anUnconfirmedCaskDoesNotClaimItsOfferedVersion() {
        let target = OutdatedItem(key: "c:editor", name: "editor", from: "1", to: "2", kind: .cask)
        let run = summary([target], verdict: .notVerified)
        let report = UpdateRunReport.make(planned: [target], summary: run, finishedAt: date,
                                          caskOperationID: UUID(), caskAppPaths: ["editor": path],
                                          stillOutdatedKeys: [], confirmed: false)
        let entry = UpdateJournalProjection.manual(run, report: report) { _ in "2" }
        #expect(entry.items.first?.installedVersion == nil)
        #expect(entry.items.first?.operationID == report.caskOperationID)
    }

    @Test func aBackgroundOperationOnlyLinksItsOwnCasks() {
        let operation = UpdateOperation(id: UUID(), startedAt: date, trigger: .background, items: [
            UpdateOperationItem(token: "editor", appPath: path.path, bundleIdentifier: nil, preUpgradeVersion: "1")
        ])
        let targets = ["editor", "other"].map {
            OutdatedItem(key: "c:" + $0, name: $0, from: nil, to: nil, kind: .cask)
        }
        let entry = UpdateJournalProjection.background(summary(targets, verdict: .succeeded),
                                                       operation: operation, finishedAt: date) { $0 == path ? "2" : nil }
        #expect(entry.items.map(\.operationID) == [operation.id, nil])
        #expect(entry.items.map(\.previousVersion) == ["1", nil])
        #expect(entry.items.map(\.installedVersion) == ["2", nil])
    }

    @Test func externalEvidenceMustMatchTheInstallationAndItsIdentifier() {
        let handoff = ManualOutdatedApp(name: "Editor", path: path, installedVersion: "1", availableVersion: "2",
                                        source: .obsidian, bundleIdentifier: "org.example.editor")
        func check(_ url: URL, _ identifier: String) -> InstallationCheck {
            let app = ApplicationInfo(path: url, name: "Editor", bundleIdentifier: identifier, version: "2.5",
                                      buildVersion: nil, installDate: nil, updateDate: nil, isManagedByBrew: false)
            return InstallationCheck(app: app, sources: [], checkedAt: date)
        }
        let foreign = [check(path, "org.example.other"), check(path.appendingPathComponent("Other"), "org.example.editor")]
        #expect(UpdateJournalProjection.external(handoff, checks: foreign).installedVersion == nil)
        let row = UpdateJournalProjection.external(handoff, checks: foreign + [check(path, "org.example.editor")])
        #expect(row.previousVersion == "1")
        #expect(row.installedVersion == "2.5")
        #expect(row.operationID == nil)
    }
}
