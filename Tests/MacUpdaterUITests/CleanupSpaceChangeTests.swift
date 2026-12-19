import Testing
@testable import WegaMacUpdater

@Suite("Measured space in Cleanup")
struct CleanupSpaceChangeTests {
    @Test func aRecheckReportsTheNetChangeSinceOpeningIncludingDecreases() {
        var space = CleanupSpaceChange()
        space.record(100)
        #expect(space.delta == nil)
        space.record(125)
        #expect(space.delta == 25)
        space.record(85)
        #expect(space.delta == -15)
        space.record(100)
        #expect(space.delta == 0)
    }

    @Test func unknownReadingsCannotConfirmReclaimedSpace() {
        var space = CleanupSpaceChange()
        space.record(-1)
        space.record(90)
        #expect(space.delta == nil)
        space.record(100)
        space.record(nil)
        #expect(space.delta == nil)
        #expect(space.available == nil)
        space.record(101)
        #expect(space.delta == 11)
    }
}
