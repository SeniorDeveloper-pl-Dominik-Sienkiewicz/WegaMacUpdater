#if DEBUG
import Testing
import MacUpdaterCore
@testable import WegaMacUpdater

@Suite("Deterministic update previews")
struct UpdatePreviewTests {
    @Test func allScenariosAreRepeatable() {
        for scenario in UpdatePreviewScenario.allCases {
            #expect(scenario.fixture == scenario.fixture)
            #expect(Set(scenario.fixture.entries.map(\.key)).count == scenario.fixture.entries.count)
        }
        #expect(UpdatePreviewScenario.allCases.count == 11)
    }

    @Test func bothListSizesExerciseTheSameSources() {
        let eight = UpdatePreviewScenario.eightResults.fixture
        let large = UpdatePreviewScenario.fiveHundredResults.fixture
        #expect(eight.entries.count == 8)
        #expect(large.entries.count == 500)
        #expect(Array(large.entries.prefix(8)) == eight.entries)
        #expect(Set(eight.packages.map(\.kind)) == [.cask, .formula, .appStore, .npm])
        #expect(eight.manual.count == 4)
        #expect(eight.downloadSize == .unknown)
        #expect(eight.manual.contains { $0.origin == .brew && $0.source == .sparkle })
        #expect(Set(eight.manual.map(\.path)).count == 4)
        #expect(eight.manual.filter { $0.name == "Example Editor" }.count == 2)
    }

    @Test func exceptionalOutcomesRemainDistinct() {
        #expect(UpdatePreviewScenario.incomplete.fixture.band.incompleteNote != nil)
        #expect(UpdatePreviewScenario.incomplete.fixture.panel.failed)
        #expect(UpdatePreviewScenario.hidden.fixture.hiddenCount > 0)
        #expect(UpdatePreviewScenario.failure.fixture.report?.count(.failed) == 1)
        #expect(UpdatePreviewScenario.interrupted.fixture.report?.wasStopped == true)
        #expect(UpdatePreviewScenario.rolledBack.fixture.report?.count(.rolledBack) == 1)
        #expect(UpdatePreviewScenario.publisherChanged.fixture.report?.unsettledPublisherChanges.count == 1)
    }
}
#endif
