import Testing
import WegaTestSupport

/// Stage 2 consent guarantees no other suite pins: what a review sheet confirms is exactly what it listed.
@Suite("Stage 2 review consent")
struct Stage2ConsentGapTests {
    private static func source(_ name: String) throws -> String {
        try PackageSourceLocator.read("Sources/MacUpdater/\(name).swift")
    }

    /// An app taken out of the Odinstaluj review is taken out of the uninstall: the confirm reads the
    /// targets the review trimmed, never the live selection, and only the leftovers still ticked.
    @Test func theUninstallConfirmRunsTheReviewsTrimmedTargetsAndTickedLeftovers() throws {
        let view = try Self.source("UninstallView")
        let confirm = try #require(view.range(of: "private func confirmUninstall(zap: Bool) {"))
        let body = view[confirm.upperBound...].prefix(900)
        #expect(body.contains("let targets = pendingUninstallTargets"))
        #expect(!body.contains("self.targets"))
        #expect(body.contains("selectedLeftovers.contains($0.url.path)"))
        let remove = try #require(view.range(of: "private func removeFromReview(_ id: String) {"))
        #expect(view[remove.upperBound...].prefix(600).contains("pendingUninstallTargets = review.targets"))
    }

    /// The Porządki sheets confirm the list they show, and a tools batch never pre-acknowledges an
    /// item in use: that stays a separate, explicit step at the item.
    @Test func thePorzadkiSheetsConfirmExactlyTheirListedItems() throws {
        let sheet = try Self.source("CleanupConfirmationSheet")
        #expect(sheet.contains("store.removeBatch(findings.map { CleanupRemovalIntent(finding: $0, inUseAcknowledged: false) })"))
        #expect(sheet.contains("onConfirm: { store.trashBatch(files) }"))
        #expect(!sheet.contains("inUseAcknowledged: true"))
    }
}
