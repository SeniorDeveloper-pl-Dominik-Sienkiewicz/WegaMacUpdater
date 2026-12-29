import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("The other sources of AI Tools: when they are read and forgotten") @MainActor
struct AIToolsSourcesStoreTests {
    private struct Situation {
        let setting: Bool?
        let isFound, isVisible, isOn: Bool
    }

    @Test func openingAPageReadsOnlyThatSource() async throws {
        let mac = AIToolsSourcesFixture()
        defer { mac.tearDown() }
        #expect(mac.store.sources == [.skills, .models], "the order of the picker, only what can be read")

        mac.wega.store.start(following: [])
        mac.store.probeAgain()
        mac.store.open(.plugins)
        #expect(mac.store.runningReads.isEmpty, "a launch, a look and the plugin page read no source")

        mac.store.open(.source(.models))
        #expect(mac.store.page == .source(.models))
        let read = try #require(mac.store.runningReads[.models])
        await mac.models.began(1)
        mac.models.finish(1, with: .sample("3 models"))
        await read.value

        #expect(mac.summary(.models) == "3 models")
        #expect(mac.store.runningReads.isEmpty)
        #expect(mac.models.reads == 1)
        #expect(mac.skills.reads == 0)
        #expect(mac.summary(.skills) == nil)
        #expect(mac.wega.reader.started == 1, "only the check of the launch")
    }

    @Test func aSourceThatNeverAnswersLeavesTheOthersUsable() async throws {
        let mac = AIToolsSourcesFixture()
        defer { mac.tearDown() }
        mac.store.open(.source(.skills))
        await mac.skills.began(1)

        for number in 1...2 {
            mac.store.open(.source(.models))
            let read = try #require(mac.store.runningReads[.models])
            await mac.models.began(number)
            mac.models.finish(number, with: .sample("answer \(number)"))
            await read.value
            #expect(mac.summary(.models) == "answer \(number)")
        }

        #expect(mac.store.runningReads[.skills] != nil)
        #expect(mac.summary(.skills) == nil)

        mac.store.open(.source(.skills))
        let retry = try #require(mac.store.runningReads[.skills])
        await mac.skills.began(2)
        mac.skills.finish(2, with: .sample("12 skills"))
        await retry.value
        #expect(mac.summary(.skills) == "12 skills", "opening the page again gets past the stuck read")
    }

    @Test func aLateAnswerOfAnOldReadChangesNothing() async throws {
        let mac = AIToolsSourcesFixture()
        defer { mac.tearDown() }
        mac.store.open(.source(.models))
        let first = try #require(mac.store.runningReads[.models])
        await mac.models.began(1)
        mac.store.checkAgain(.models)
        let second = try #require(mac.store.runningReads[.models])
        await mac.models.began(2)
        mac.store.checkAgain(.models)
        let third = try #require(mac.store.runningReads[.models])
        await mac.models.began(3)

        mac.models.finish(1, with: .sample("before the newest"))
        await first.value
        #expect(mac.summary(.models) == nil)
        #expect(mac.store.runningReads[.models] != nil, "the newest read still runs")

        mac.models.finish(3, with: .sample("newest"))
        await third.value
        mac.models.finish(2, with: .sample("after the newest"))
        await second.value
        #expect(mac.summary(.models) == "newest")
        #expect(mac.store.runningReads.isEmpty)
    }

    @Test func theSwitchForgetsEverySourceAndKeepsThemUnread() async throws {
        let mac = AIToolsSourcesFixture()
        defer { mac.tearDown() }
        mac.store.open(.source(.models))
        let models = try #require(mac.store.runningReads[.models])
        await mac.models.began(1)
        mac.models.finish(1, with: .sample("3 models"))
        await models.value
        mac.store.open(.source(.skills))
        let skills = try #require(mac.store.runningReads[.skills])
        await mac.skills.began(1)

        let toggle = AIToolsSettingsCard.switchBinding(for: mac.wega.store, sources: mac.store)
        #expect(toggle.wrappedValue)
        toggle.wrappedValue = false

        #expect(mac.wega.storedSetting == false)
        #expect(mac.store.isSwitchedOff)
        #expect(mac.store.readings.isEmpty)
        #expect(mac.store.runningReads.isEmpty)
        mac.skills.finish(1, with: .sample("12 skills"))
        await skills.value
        #expect(mac.store.readings.isEmpty, "an answer from before the switch")

        mac.store.open(.source(.models))
        mac.store.checkAgain(.skills)
        #expect(mac.store.runningReads.isEmpty)
        #expect(!mac.store.hasRows)

        toggle.wrappedValue = true
        mac.store.open(mac.store.page)
        #expect(mac.store.runningReads[.models] != nil)
    }

    @Test func anotherToolOpensTheSectionWithoutClaudeCode() {
        let situations = [
            Situation(setting: nil, isFound: true, isVisible: true, isOn: true),
            Situation(setting: nil, isFound: false, isVisible: false, isOn: false),
            Situation(setting: false, isFound: true, isVisible: true, isOn: false),
            Situation(setting: true, isFound: false, isVisible: true, isOn: true),
        ]
        for situation in situations {
            let mac = AIToolsSourcesFixture(setting: situation.setting, probe: .nothing,
                                            isOtherToolFound: situation.isFound)
            defer { mac.tearDown() }
            #expect(AIToolsWindowFacts(mac.wega.store, sources: mac.store).isVisible == situation.isVisible, "\(situation)")
            #expect(mac.store.isSwitchOn == situation.isOn, "\(situation)")
            #expect(mac.wega.storedSetting == situation.setting, "detection is never written down: \(situation)")
        }

        let withoutPages = AIToolsSourcesFixture(probe: .nothing, isOtherToolFound: true, hasProviders: false)
        defer { withoutPages.tearDown() }
        withoutPages.store.probeAgain()
        #expect(!withoutPages.store.isSectionVisible, "nothing to show for the tool")
    }

    @Test func onlyAFolderOfAnAIToolCountsAsOne() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "ai-tools-sources-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        for other in [".claude", ".vscode", ".agents"] {
            try FileManager.default.createDirectory(at: home.appending(path: other), withIntermediateDirectories: true)
        }
        #expect(!AIToolsSourcesStore.hasOtherTool(in: home))
        try FileManager.default.createDirectory(at: home.appending(path: ".codex"), withIntermediateDirectories: true)
        #expect(AIToolsSourcesStore.hasOtherTool(in: home))
    }

    @Test func theSidePanelBelongsToTheOpenPage() async throws {
        let mac = AIToolsSourcesFixture()
        defer { mac.tearDown() }
        await mac.wega.check(.result(AIToolsSamples.result()))
        func hasList() -> Bool { AIToolsWindowFacts(mac.wega.store, sources: mac.store).hasList }
        #expect(hasList())

        for (number, entries) in [(1, []), (2, ["llama"])] {
            mac.store.open(.source(.models))
            let read = try #require(mac.store.runningReads[.models])
            await mac.models.began(number)
            mac.models.finish(number, with: .sample("models", entries: entries))
            await read.value
            #expect(hasList() == !entries.isEmpty)
        }
        mac.store.open(.source(.skills))
        #expect(!hasList(), "not read yet")
        mac.store.open(.plugins)
        #expect(hasList())
    }
}
