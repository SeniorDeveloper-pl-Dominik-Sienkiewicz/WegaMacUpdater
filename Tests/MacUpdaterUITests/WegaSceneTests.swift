import Testing
@testable import WegaMacUpdater

@MainActor
struct WegaSceneTests {
    @Test func aPartialOrUnconfirmedResultNeverCelebrates() {
        #expect(WegaScene.scanResult(count: 0, complete: false) == .sad)
        #expect(WegaScene.scanResult(count: 3, complete: false) == .sad)
        #expect(WegaScene.scanResult(count: 0, complete: true) == .sleep)
        #expect(WegaScene.scanResult(count: 3, complete: true) == .alert)
        #expect(WegaScene.summary(updated: 0, planned: 0, complete: true) == .sad)
        #expect(WegaScene.summary(updated: 1, planned: 2, complete: true) == .sad)
        #expect(WegaScene.summary(updated: 2, planned: 2, complete: false) == .sad)
        #expect(WegaScene.summary(updated: 2, planned: 2, complete: true) == .happy)
    }

    @Test func aHiddenOrOccupiedCompanionNeverStartsAChase() {
        #expect(WegaScene.canPlay(.idle, portrait: .none, hidden: false))
        #expect(!WegaScene.canPlay(.happy, portrait: .body, hidden: false))
        #expect(!WegaScene.canPlay(.happy, portrait: .band, hidden: false))
        #expect(!WegaScene.canPlay(.happy, portrait: .none, hidden: true))
        for pose in [WegaPose.returning, .watching, .sad, .sleep, .alert] {
            #expect(!WegaScene.canPlay(pose, portrait: .none, hidden: false))
        }
    }
}
