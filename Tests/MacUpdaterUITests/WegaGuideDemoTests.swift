import Testing
@testable import WegaMacUpdater

@Suite("Guide navigation and isolated practice")
@MainActor
struct WegaGuideDemoTests {
    @Test func navigationStopsAtTheFirstAndLastSteps() {
        let demo = WegaGuideDemo()
        demo.back()
        #expect(demo.step == .welcome)
        demo.next()
        #expect(demo.step == .sources)
        demo.next()
        #expect(demo.step == .selection)
        demo.next()
        #expect(demo.step == .backup)
        demo.next()
        #expect(demo.step == .start)
        demo.next()
        #expect(demo.step == .start)
    }

    @Test func inspectingFirefoxDoesNotSelectItAndOnlyThisSessionKeepsThePracticeQueue() {
        let demo = WegaGuideDemo(step: .selection)
        demo.showDetails.toggle()
        #expect(demo.queueCount == 0)
        demo.selected = true
        demo.showDetails.toggle()
        demo.next()
        demo.hasBackup = false
        demo.back()
        #expect(demo.step == .selection)
        #expect(demo.queueCount == 1)
        demo.next()
        #expect(!demo.hasBackup)
        #expect(WegaGuideDemo().queueCount == 0)
        demo.back()
        demo.selected = false
        #expect(demo.queueCount == 0)
    }
}
