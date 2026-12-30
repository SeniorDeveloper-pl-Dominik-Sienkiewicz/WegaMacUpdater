import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport

@testable import WegaMacUpdater

private struct StartupDiskOnly: MountTableReading {
    func mountPoints() -> [String] { ["/"] }
}

@Suite("The project folders of AI Tools: when the skills are read again") @MainActor
struct AIToolsProjectFoldersSettingsTests {
    private let app = URL(filePath: "/Users/wega/app", directoryHint: .isDirectory)

    private func model(_ defaults: UserDefaults) -> AIToolsProjectFoldersModel {
        AIToolsProjectFoldersModel(
            defaults: defaults,
            protectedLocations: ProtectedLocationGuard(
                home: URL(filePath: "/Users/wega", directoryHint: .isDirectory), mounts: StartupDiskOnly()
            )
        )
    }

    @Test func aChangedListReadsTheSkillsAgainOnlyWhenTheirPageWasRead() async throws {
        let (defaults, teardown) = TestDefaults.isolated("ai-tools-project-folders-model")
        defer { teardown() }
        let mac = AIToolsSourcesFixture()
        defer { mac.tearDown() }
        let model = model(defaults)

        model.add(app, rereading: mac.store)
        #expect(model.folders.map(\.path) == ["/Users/wega/app"])
        #expect(mac.store.runningReads.isEmpty, "nobody has opened the page")

        mac.store.open(.source(.skills))
        await mac.skills.began(1)
        model.remove(app, rereading: mac.store)
        await mac.skills.began(2)
        try #require(mac.skills.reads == 2, "the running read has the old list")

        let second = try #require(mac.store.runningReads[.skills])
        mac.skills.finish(2, with: .sample("12 skills"))
        await second.value
        model.add(app, rereading: mac.store)
        await mac.skills.began(3)
        #expect(mac.skills.reads == 3, "a page that was read is read again")

        model.add(app, rereading: mac.store)
        #expect(model.rejection == .alreadyListed)
        await mac.skills.began(4)
        #expect(mac.skills.reads == 3, "a refused folder changes nothing")
        #expect(mac.models.reads == 0)
    }

    @Test func switchingTheSectionOffReadsNothingAndHidesTheCard() async throws {
        let (defaults, teardown) = TestDefaults.isolated("ai-tools-project-folders-off")
        defer { teardown() }
        let mac = AIToolsSourcesFixture()
        defer { mac.tearDown() }
        let model = model(defaults)
        mac.store.open(.source(.skills))
        await mac.skills.began(1)
        #expect(AIToolsProjectFoldersCard.isShown(for: mac.store))

        mac.store.setSwitch(false)
        model.add(app, rereading: mac.store)
        model.remove(app, rereading: mac.store)

        #expect(mac.store.runningReads.isEmpty)
        await mac.skills.began(2)
        #expect(mac.skills.reads == 1)
        #expect(!AIToolsProjectFoldersCard.isShown(for: mac.store))
        #expect(!AIToolsProjectFoldersCard.isShown(for: nil))
    }
}
