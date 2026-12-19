import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Read-only cleanup selection details") @MainActor
struct CleanupDetailsTests {
    @Test func changingSelectionDoesNotExpandAReviewOrIncludeAnotherCategory() {
        let home = URL(filePath: "/Demo")
        let findings = ["one", "two"].map { name in
            let url = home.appending(component: name)
            return CleanupFinding(
                detector: .gradle, tool: name, path: url, realpath: url, source: nil, version: nil,
                size: 200, status: .unused, reason: .unusedGradleDistribution, action: .trash([url]),
                risk: .low, bucket: .needsDecision, identity: nil
            )
        }
        let path = CleanupPathSnapshot(entries: [], ignoredEntries: [], shell: nil, capturedAt: nil, isApproximate: true)
        let report = CleanupReport(createdAt: .distantPast, path: path, findings: findings, notes: [], skippedProtected: [])
        var selection = CleanupSelection()
        selection.toggle(findings[0].id)
        func preview() -> [String] {
            CleanupDetails.items(selection: selection, page: .tools, results: .tools(report, mapEnabled: false), home: home).map(\.id)
        }
        let original = selection
        #expect(preview() == [findings[0].id])
        #expect(selection == original)
        selection.toggle(findings[0].id)
        selection.toggle(findings[1].id)
        #expect(preview() == [findings[1].id])
        selection.show(.installers)
        selection.toggle(findings[1].id)
        #expect(preview().isEmpty)
    }
}
