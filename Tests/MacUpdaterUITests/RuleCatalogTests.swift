import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Rule scope and current impact")
struct RuleCatalogTests {
    private func app(_ path: String, alias: String? = nil) -> ManualOutdatedApp {
        var item = ManualOutdatedApp(name: "Notes", path: URL(fileURLWithPath: path),
                                     installedVersion: "1", availableVersion: "2", source: .obsidian)
        item.caskPolicyToken = alias
        return item
    }

    @Test func contextIncludesOnlyTheSelectedInstallationAndItsResolvedAlias() {
        let first = app("/A/Notes.app", alias: "notes")
        let other = app("/B/Notes.app")
        let scope = RuleSubject(.manual(first))
        #expect(scope.keys == [first.policyKey, "c:notes"])
        #expect(!scope.keys.contains(other.policyKey))
        let catalog = RuleCatalog(packages: [], manual: [first, other])
        #expect(catalog.affected(by: .init(key: "c:notes", displayName: "notes", policy: .ignored)) == ["Notes"])
        #expect(catalog.affected(by: .init(key: other.policyKey, displayName: "Notes", policy: .skipped(version: "1"))).isEmpty)
    }

    @Test func aNewReleaseSurfacesDespiteAnOlderSkip() {
        let item = OutdatedItem(key: "f:git", name: "git", from: "1", to: "3", kind: .formula)
        let catalog = RuleCatalog(packages: [item], manual: [])
        func affected(_ policy: UpdatePolicy) -> [String] {
            catalog.affected(by: .init(key: item.key, displayName: item.name, policy: policy))
        }
        #expect(affected(.skipped(version: "2")).isEmpty)
        #expect(affected(.skipped(version: "3")) == ["git"])
        #expect(affected(.pinned(version: "2")) == ["git"])
        #expect(affected(.pinned(version: "3")).isEmpty)
    }
}
