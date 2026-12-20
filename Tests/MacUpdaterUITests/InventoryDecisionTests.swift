import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Why an installation has no visible update")
struct InventoryDecisionTests {
    @Test func aHiddenOfferNamesTheSkippedVersionViaItsVerifiedCask() {
        let app = ApplicationInfo(path: URL(fileURLWithPath: "/fixture/Example.app"), name: "Example",
                                  bundleIdentifier: "test.fixture", version: "1", installDate: nil, updateDate: nil,
                                  isManagedByBrew: true, caskToken: "example")
        let now = Date(timeIntervalSince1970: 1000)
        var record = InstallationCheck(app: app, sources: [
            .init(source: "Sparkle", outcome: .outdated, availableVersion: "2.0", policyKey: "manual:fixture")
        ], checkedAt: now)
        let policies: [String: UpdatePolicy] = ["c:example": .skipped(version: "2.0")]
        #expect(InventoryCheckPresentation(app: app, check: record, policies: policies, now: now).status == .updateAvailable)
        record.caskToken = "example"
        let hidden = InventoryCheckPresentation(app: app, check: record, policies: policies, now: now)
        #expect(hidden.status == .excluded)
        #expect(hidden.title == trf("Pominięta wersja %@", "2.0"))
        let old = InventoryCheckPresentation(app: app, check: record, policies: policies, now: now.addingTimeInterval(86_401))
        #expect(old.status == .stale)
        #expect(old.title != hidden.title)
    }
}
