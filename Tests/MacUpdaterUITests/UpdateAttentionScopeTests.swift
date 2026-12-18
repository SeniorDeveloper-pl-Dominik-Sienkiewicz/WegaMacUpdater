import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Updates requiring attention") @MainActor
struct UpdateAttentionScopeTests {
    private enum StubError: Error { case unexpected }

    @Test func attentionDoesNotQueueOrdinaryUpdatesOrTakeoversAutomatically() {
        let scan = makeScanStoreRuntimeHarness(runner: ScanStoreRuntimeProcessRunner { _ in
            throw StubError.unexpected
        }).store
        let takeover = app("Takeover", managed: false)
        let managed = app("Managed", managed: true)
        let security = app("Security", managed: true, security: true)
        let handoff = ManualOutdatedApp(name: "Vendor", path: URL(fileURLWithPath: "/TestApplications/Vendor.app"),
                                        installedVersion: "1", availableVersion: "2", source: .obsidian)
        scan.manualOutdated = [takeover, managed, security, handoff]
        for candidate in ["Takeover", "Managed", "Security"] {
            scan.caskProfiles[candidate.lowercased()] = CaskArtifactProfile(token: candidate.lowercased(), homepage: nil, artifacts: [
                CaskArtifact(kind: .app, names: ["\(candidate).app"])
            ])
        }
        scan.brewOutdated = BrewOutdated(
            formulae: [BrewOutdatedItem(name: "wget", installedVersions: ["1"], currentVersion: "2")],
            casks: [BrewOutdatedItem(name: "docker-desktop", installedVersions: ["1"], currentVersion: "2")]
        )
        let attentionKeys = Set([takeover, security].map(QueuedCaskReplacement.key(for:)))
        #expect(Set(scan.manualUpdates(for: .attention).map(\.name)) == ["Takeover", "Security", "Vendor"])
        #expect(scan.scopeCounts.all == 6)
        #expect(scan.scopeCounts.security == 1)
        #expect(scan.scopeCounts.attention == 4)
        #expect(scan.handOffCount(for: .attention) == 2)
        #expect(scan.requiresAttention(takeover))
        #expect(!scan.requiresAttention(managed))
        #expect(scan.unresolvedDockerItems.map(\.name) == ["docker-desktop"])
        #expect(Set(scan.queueableCaskReplacements(for: .attention).map(\.key)) == attentionKeys)
        scan.selected = Set([takeover, managed, security].map(QueuedCaskReplacement.key(for:))).union(["f:wget"])
        scan.restrictSelection(to: .attention)
        #expect(scan.selected == attentionKeys)
        #expect(Set(scan.updateTargets(for: .attention).map(\.key)) == attentionKeys)
        scan.selected = []
        scan.status = .results
        scan.selectAllVisible(filter: .attention)
        #expect(scan.selected.isEmpty)
        scan.manualOutdated.append(handoff)
        #expect(scan.scopeCounts.all == 6)
        #expect(scan.scopeCounts.attention == 4)
        #expect(scan.updateCount.total == 6)
    }

    private func app(_ name: String, managed: Bool, security: Bool = false) -> ManualOutdatedApp {
        ManualOutdatedApp(name: name, path: URL(fileURLWithPath: "/Applications/\(name).app"),
                          installedVersion: "1", availableVersion: "2", source: .cask(token: name.lowercased()),
                          releaseNotes: security ? ReleaseNotes(html: "Critical security fix") : nil,
                          bundleIdentifier: "com.example.scope.\(name.lowercased())", caskPolicyToken: managed ? name.lowercased() : nil)
    }
}
