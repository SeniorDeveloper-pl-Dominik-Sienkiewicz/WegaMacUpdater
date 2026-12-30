import Testing
@testable import WegaMacUpdater

@Suite("Settling what an earlier launch left open") @MainActor
struct AIToolsStoreSettlingTests {
    @MainActor
    private final class Log {
        var steps: [String] = []
    }

    private func settling(_ log: Log) -> AIToolsSettling {
        AIToolsSettling(
            settle: {
                await Task.yield()
                log.steps.append("settled")
            },
            removeOldCopies: {
                await Task.yield()
                log.steps.append("old copies")
            }
        )
    }

    @Test func switchedOnAtLaunchItSettlesOnceAndAChangeWaits() async {
        let log = Log()
        let settling = settling(log)
        settling.start(isSwitchedOff: false)
        settling.start(isSwitchedOff: false)
        settling.switchedOn()
        await settling.wait()
        #expect(log.steps == ["settled"])
    }

    @Test func switchedOffAtLaunchItSettlesOnceTheSectionIsSwitchedOnAndAChangeWaits() async {
        let wega = AIToolsStoreFixture(setting: false)
        defer { wega.tearDown() }
        let log = Log()
        let settling = settling(log)
        wega.store.whenSwitchedOn = { settling.switchedOn() }
        settling.start(isSwitchedOff: true)
        await settling.wait()
        #expect(log.steps == ["old copies"], "no tool is read while the section is off")

        wega.store.setSwitch(true)
        await settling.wait()
        #expect(log.steps == ["old copies", "settled"])

        wega.store.setSwitch(false)
        wega.store.setSwitch(true)
        await settling.wait()
        #expect(log.steps == ["old copies", "settled"])
    }

    @Test func switchedOnWhileTheOldCopiesGoItSettlesAfterThem() async {
        let log = Log()
        let settling = settling(log)
        settling.start(isSwitchedOff: true)
        settling.switchedOn()
        await settling.wait()
        #expect(log.steps == ["old copies", "settled"])
    }
}
