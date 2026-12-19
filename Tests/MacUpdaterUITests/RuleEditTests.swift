import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Undoing visibility rule edits")
@MainActor
struct RuleEditTests {
    private func withStore(_ check: (ScanStore, UpdatePolicyStore, OutdatedItem) throws -> Void) throws {
        let (defaults, teardown) = TestDefaults.isolated("rule-edits")
        defer { teardown() }
        let policies = UpdatePolicyStore(defaults: defaults)
        let scan = ScanStore(announcer: RecordingAnnouncer(), policyStore: policies)
        scan.brewOutdated = .init(formulae: [
            .init(name: "tool", installedVersions: ["1"], currentVersion: "2")
        ], casks: [])
        let item = try #require(scan.allItems.first)
        try check(scan, policies, item)
    }

    @Test func removingAPinCanBeUndoneWithoutRequeuingTheItem() throws {
        try withStore { scan, policies, item in
            scan.selected = [item.key]
            scan.pinRule(key: item.key, name: item.name, version: " 1 ", message: "Pinned")
            let entry = try #require(policies.entries[item.key])
            #expect(scan.rulesHidingResults == [entry])
            #expect(scan.selected.isEmpty)
            scan.removeRule(entry, message: "Restored")
            let removal = try #require(scan.ruleUndo)
            #expect(scan.rulesHidingResults.isEmpty && scan.selected.isEmpty)
            #expect(scan.allItems == [item])
            scan.selected = [item.key]
            scan.undoRuleChange(id: removal.id)
            #expect(policies.policy(for: item.key) == .pinned(version: "1"))
            #expect(scan.selected.isEmpty && scan.ruleUndo == nil)
        }
    }

    @Test func anOldUndoCannotRevertANewerEditEvenWhenTheRuleLooksTheSame() throws {
        try withStore { scan, policies, item in
            scan.ignoreItem(item)
            let first = try #require(scan.ruleUndo)
            scan.skipItem(item)
            scan.ignoreItem(item)
            let latest = try #require(scan.ruleUndo)
            scan.undoRuleChange(id: first.id)
            #expect(policies.policy(for: item.key) == .ignored)
            #expect(scan.ruleUndo == latest)
            scan.undoRuleChange(id: latest.id)
            #expect(policies.policy(for: item.key) == .skipped(version: "2"))
            scan.brewOutdated = .init(formulae: [
                .init(name: "tool", installedVersions: ["1"], currentVersion: "3")
            ], casks: [])
            #expect(scan.rulesHidingResults.isEmpty && scan.allItems.first?.to == "3")
            #expect(policies.sortedEntries.count == 1)
        }
    }

    @Test func staleRemovalAndBusyEditsCannotOverwriteCurrentPolicies() throws {
        try withStore { scan, policies, item in
            scan.ignoreItem(item)
            let entry = try #require(policies.entries[item.key])
            scan.skipItem(item)
            let notice = try #require(scan.ruleUndo)
            scan.removeRule(entry, message: "Old")
            #expect(scan.ruleUndo == notice)
            scan.updating = true
            scan.pinRule(key: item.key, name: item.name, version: "1", message: "Pin")
            scan.undoRuleChange(id: notice.id)
            #expect(policies.policy(for: item.key) == .skipped(version: "2"))
        }
    }

    @Test func anotherEditInvalidatesAnUndoOfRemovalEvenIfTheRuleIsRemovedAgain() throws {
        try withStore { scan, policies, item in
            scan.ignoreItem(item)
            let entry = try #require(policies.entries[item.key])
            scan.removeRule(entry, message: "Removed")
            let removed = try #require(scan.ruleUndo)
            policies.restore(entry)
            policies.remove(key: item.key)
            scan.undoRuleChange(id: removed.id)
            #expect(scan.ruleUndo == nil)
            #expect(policies.isEmpty)
        }
    }
}
