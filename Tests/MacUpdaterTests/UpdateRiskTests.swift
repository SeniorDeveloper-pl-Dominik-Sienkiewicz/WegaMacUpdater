import Testing
@testable import MacUpdaterCore

@Suite("Update planning with incomplete evidence")
struct UpdateRiskTests {
    @Test func onlyKnownPublisherSignatureChecksumAndRollbackLowerRisk() {
        let known = TeamIDAudit.unchanged(teamID: "TEST")
        #expect(UpdateRisk.assess(known, true, .present, .protected) == .lower)
        #expect(UpdateRisk.assess(known, nil, .present, .protected) == .unknown)
        #expect(UpdateRisk.assess(known, true, .unknown, .protected) == .unknown)
        #expect(UpdateRisk.assess(known, true, .notApplicable, nil) == .unknown)
        #expect(UpdateRisk.assess(.firstSeen(teamID: "TEST"), true, .present, .protected) == .unknown)
        #expect(UpdateRisk.assess(known, true, .present, .unprotected(.noAppBundle)) == .limited)
        #expect(UpdateRisk.assess(nil, false, .unknown, nil) == .high)
        #expect(UpdateRisk.assess(.changed(old: "TEST", new: nil), true, .present, .protected) == .high)
        #expect(UpdateRisk.assess(nil, nil, .absent, nil) == .high)
    }
}
