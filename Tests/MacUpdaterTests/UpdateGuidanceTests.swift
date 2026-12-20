import Testing
@testable import MacUpdaterCore

@Suite("Recovery advice and scan scope")
struct UpdateGuidanceTests {
    @Test func publisherAndRestoreFailuresTakePrecedenceOverRetryAdvice() {
        #expect(UpdateGuidance.forVerdict(.succeeded) == nil)
        #expect(UpdateGuidance.forVerdict(.executionFailed) == .inspectLog)
        #expect(UpdateGuidance.forVerdict(.notVerified) == .rescan)
        #expect(UpdateGuidance.forVerdict(.rollbackFailed) == .manualRestore)
        #expect(UpdateGuidance.forVerdict(.executionFailedWithPublisherChange(old: "A", new: nil)) == .verifyPublisher)
        #expect(UpdateGuidance.forVerdict(.executionFailedAfterPublisherRollback(old: "A", new: "B")) == .verifyPublisher)
        #expect(UpdateGuidance.forVerdict(.rolledBack) == .keepPrevious)
    }

    @Test func reusesOnlyProfilesRequestedInThisScanAndFetchesMissingReplacements() {
        let known = CaskArtifactProfile(token: "known", artifacts: [.init(kind: .app)])
        let info = BrewCaskInfo(profiles: [known, .init(token: "filtered")])
        let reuse = ScanProfileReuse(tokens: ["known", "extra"], info: info)
        #expect(reuse.known == [known])
        #expect(reuse.missing == ["extra"])
        #expect(ScanProfileReuse(tokens: ["known"], info: info).missing.isEmpty)
        #expect(ScanProfileReuse(tokens: ["known"], info: nil).missing == ["known"])
    }
}
