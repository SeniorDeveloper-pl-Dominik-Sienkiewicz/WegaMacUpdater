import AppKit
import MacUpdaterCore
import SwiftUI
import Testing
@testable import WegaMacUpdater

/// What „Narzędzia AI” says as a whole screen: the band, the warning over a previous result, the
/// states without a list, and what it tells the window around it.
@Suite("The AI Tools section") @MainActor
struct AIToolsSectionTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private struct OtherInstalls {
        let count: Int
        let projectsOnly: Bool
        let message: String
    }

    /// The day after `AIToolsSamples.checkedAt`, which is at 10:14 UTC.
    private static let nextDay = AIToolsSamples.checkedAt.addingTimeInterval(24 * 60 * 60)

    private static func plugins(_ count: Int, _ comparison: AIToolsComparison, from first: Int = 0) -> [AIToolsPlugin] {
        (first..<(first + count)).map { AIToolsSamples.plugin(name: "plugin-\($0)", comparison: comparison) }
    }

    private static func band(
        _ section: AIToolsStore.Section, _ result: AIToolsCheckResult?, age: AIToolsStore.Age = .current,
        isChecking: Bool = false
    ) -> AIToolsBand? {
        AIToolsSectionText.band(section, result: result, age: age, isChecking: isChecking,
                                now: nextDay, calendar: calendar)
    }

    @Test func theSummaryLeavesOutEveryPartWithZero() {
        let unsure = AIToolsComparison.noData(.catalogStatesNothing)
        let all = AIToolsSamples.result(plugins: Self.plugins(4, .equal) + Self.plugins(2, .newer, from: 4)
            + Self.plugins(3, unsure, from: 6))
        let one = AIToolsSamples.result(plugins: Self.plugins(1, .equal))
        let attentionOnly = AIToolsSamples.result(plugins: Self.plugins(1, unsure))
        withLanguage(.pl) {
            #expect(AIToolsSectionText.summary(all) == "9 pluginów · 2 z nowszą wersją · 3 wymagają uwagi")
            #expect(AIToolsSectionText.summary(one) == "1 plugin")
            #expect(AIToolsSectionText.summary(attentionOnly) == "1 plugin · 1 wymaga uwagi")
        }
        withLanguage(.en) {
            #expect(AIToolsSectionText.summary(all) == "9 plugins · 2 with a newer version · 3 need attention")
            #expect(AIToolsSectionText.summary(attentionOnly) == "1 plugin · 1 needs attention")
        }
    }

    @Test func theBandRunsDuringTheFirstReadAndKeepsItsSummaryDuringALaterCheck() {
        let result = AIToolsSamples.result()
        withLanguage(.pl) {
            #expect(Self.band(.firstRead, nil)
                == AIToolsBand(summary: "Czytam dane Claude Code…", isScanning: true, hasButton: true))
            #expect(Self.band(.list, result) == AIToolsBand(summary: "1 plugin", isScanning: false, hasButton: true))
            #expect(Self.band(.list, result, isChecking: true)
                == AIToolsBand(summary: "1 plugin", isScanning: true, hasButton: true))
            #expect(Self.band(.zeroPlugins, AIToolsSamples.result(plugins: [])) == AIToolsBand(
                summary: "0 pluginów Claude Code zainstalowanych dla Ciebie", isScanning: false, hasButton: false))
            for section in [AIToolsStore.Section.off, .notFound, .noPermission, .damaged] {
                #expect(Self.band(section, nil) == nil, "\(section)")
            }
        }
    }

    @Test func aPreviousResultSaysWhenItIsFromAndOnlyAFailedReadWarns() async throws {
        let fixture = AIToolsStoreFixture(saved: AIToolsSamples.result(plugins: Self.plugins(9, .equal)))
        defer { fixture.tearDown() }
        let store = fixture.store
        let previous = "Poprzedni wynik z wczoraj, 10:14 · 9 pluginów Claude Code"
        try withLanguage(.pl) {
            let restored = try #require(Self.band(store.section, store.result, age: store.age))
            #expect(restored.summary == previous)
            #expect(AIToolsSectionText.warning(age: store.age, result: store.result,
                                               now: Self.nextDay, calendar: Self.calendar) == nil)
            #expect(!store.refreshContext.isCurrent)
        }

        let causes: [(AIToolsCheckFailure, String)] = [
            (.noPermission, "macOS nie pozwala mi czytać folderu ~/.claude. Sprawdź uprawnienia tego folderu."),
            (.damagedData, "Lista pluginów jest uszkodzona albo zapisana w formacie, którego nie znam. "
                + "Niczego w niej nie zmieniłam."),
        ]
        for (cause, sentence) in causes {
            await fixture.check(.failed(cause))
            try withLanguage(.pl) {
                let band = try #require(Self.band(store.section, store.result, age: store.age))
                #expect(band.summary == previous)
                #expect(AIToolsSectionText.warning(age: store.age, result: store.result,
                                                   now: Self.nextDay, calendar: Self.calendar)
                    == AIToolsWarning(title: "Nie udało się teraz odczytać danych Claude Code",
                                      message: "Pokazuję wynik z wczoraj, 10:14. Mógł się zmienić. " + sentence))
                #expect(!store.refreshContext.isCurrent)
            }
        }

        await fixture.check(.result(AIToolsSamples.result()))
        #expect(store.refreshContext.isCurrent)
        #expect(store.refreshContext.commandFound)
    }

    @Test func eachStateWithoutAListHasItsOwnTitleTextAndButton() {
        let states: [(AIToolsStore.Section, AIToolsEmptyState)] = [
            (.zeroPlugins, AIToolsEmptyState(
                title: "Nie masz jeszcze pluginów",
                message: "Znalazłam Claude Code, ale nie ma w nim pluginów zainstalowanych dla Ciebie.",
                action: .checkAgain)),
            (.notFound, AIToolsEmptyState(
                title: "Nie znalazłam Claude Code",
                message: "Nie widzę jego danych na tym Macu. Sprawdzanie aplikacji działa jak zwykle.",
                action: .checkAgain)),
            (.noPermission, AIToolsEmptyState(
                title: "Nie mam dostępu do danych Claude Code",
                message: "macOS nie pozwala mi czytać folderu ~/.claude. Sprawdź uprawnienia tego folderu.",
                action: .checkAgain)),
            (.damaged, AIToolsEmptyState(
                title: "Nie umiem odczytać danych Claude Code",
                message: "Lista pluginów jest uszkodzona albo zapisana w formacie, którego nie znam. "
                    + "Niczego w niej nie zmieniłam.",
                action: .checkAgain)),
            (.off, AIToolsEmptyState(
                title: "Nie sprawdzam narzędzi AI",
                message: "Sprawdzanie narzędzi AI jest wyłączone w ustawieniach. "
                    + "Niczego tu nie czytam i nic stąd nie wlicza się do liczników.",
                action: .openSettings)),
        ]
        let empty = AIToolsSamples.result(plugins: [])
        withLanguage(.pl) {
            for (section, state) in states {
                #expect(AIToolsSectionText.emptyState(section, result: empty) == state, "\(section)")
            }
            #expect(AIToolsSectionText.emptyState(.list, result: empty) == nil)
            #expect(AIToolsSectionText.emptyState(.firstRead, result: nil) == nil)
        }
        withLanguage(.en) {
            #expect(AIToolsSectionText.emptyState(.off, result: nil)?.title == "I'm not checking AI tools")
            #expect(AIToolsSectionText.emptyState(.notFound, result: nil)?.title == "I didn't find Claude Code")
        }
    }

    @Test func theStateWithoutPluginsCountsTheOtherInstalls() {
        let first = "Znalazłam Claude Code, ale nie ma w nim pluginów zainstalowanych dla Ciebie."
        let cases = [
            OtherInstalls(count: 0, projectsOnly: true, message: first),
            OtherInstalls(count: 3, projectsOnly: true,
                          message: first + " 3 inne należą do projektów, więc ich tu nie pokazuję."),
            OtherInstalls(count: 3, projectsOnly: false,
                          message: first + " 3 inne mają inny zakres, więc ich tu nie pokazuję."),
        ]
        withLanguage(.pl) {
            for entry in cases {
                let result = AIToolsSamples.result(plugins: [], otherScopeCount: entry.count,
                                                   otherScopesAreProjectsOnly: entry.projectsOnly)
                #expect(AIToolsSectionText.emptyState(.zeroPlugins, result: result)?.message == entry.message)
            }
        }
    }

    @Test func theScreenReportsItsOwnWegaAndKeepsOnlyASelectionItStillShows() {
        for section in [AIToolsStore.Section.off, .firstRead, .zeroPlugins, .notFound, .noPermission, .damaged] {
            #expect(AIToolsSectionText.hidesCompanion(section, isChecking: false), "\(section)")
        }
        #expect(!AIToolsSectionText.hidesCompanion(.list, isChecking: false))
        #expect(AIToolsSectionText.hidesCompanion(.list, isChecking: true))

        let plugin = AIToolsSamples.plugin()
        let gone = AIToolsSamples.plugin(name: "removed")
        let result = AIToolsSamples.result(plugins: [plugin])
        #expect(AIToolsSectionText.keptSelection(plugin.id, section: .list, result: result) == plugin.id)
        #expect(AIToolsSectionText.keptSelection(gone.id, section: .list, result: result) == nil)
        #expect(AIToolsSectionText.keptSelection(plugin.id, section: .off, result: result) == nil)
    }

    @Test func theEndOfARefreshIsAnnouncedOnceWithTheTextAtTheCatalog() {
        let catalog = AIToolsSamples.catalog()
        func announcement(_ before: AIToolsRefreshState?, _ after: AIToolsRefreshState?) -> (said: String?, shown: String) {
            let context = AIToolsRefreshContext(
                commandFound: true, isCurrent: true, refreshes: after.map { [catalog.name: $0] } ?? [:], resultDate: nil)
            let said = AIToolsSectionText.announcement(
                from: before.map { [catalog.name: $0] } ?? [:], in: context, catalogs: [catalog], now: Self.nextDay)
            return (said, AIToolsCatalogText.control(for: catalog, in: context, now: Self.nextDay).text)
        }
        withLanguage(.pl) {
            for outcome in AIToolsRefreshOutcome.allCases where outcome != .stopped {
                let end = announcement(.running, .ended(outcome))
                #expect(end.said == end.shown, "\(outcome)")
            }
            #expect(announcement(.running, .ended(.unreachable)).said?
                .hasPrefix("Nie udało się odświeżyć katalogu.") == true)
            #expect(announcement(.running, .ended(.stopped)).said == nil)
            #expect(announcement(.running, nil).said == nil)
            #expect(announcement(nil, .running).said == nil)
            #expect(announcement(.running, .running).said == nil)
            #expect(announcement(.ended(.done), .ended(.done)).said == nil)
        }
    }

    @Test(arguments: [AppLanguage.pl, .en])
    func aVeryLongNameFitsTheNarrowestDetailColumn(language: AppLanguage) async {
        let name = "quarterly-release-notes-and-changelog-assistant-for-every-team-and-repository"
        let plugin = AIToolsSamples.plugin(
            name: name, catalog: name, comparison: .notComparable(.versionsWithoutOrder))
        let fixture = AIToolsStoreFixture()
        defer { fixture.tearDown() }
        await fixture.check(.result(AIToolsSamples.result(
            plugins: [plugin], catalogs: [AIToolsSamples.catalog(name: name)], otherScopeCount: 3)))

        withLanguage(language) {
            let view = AIToolsView(store: fixture.store, selection: .constant(plugin.id),
                                   onRefresh: { _ in }, onStop: {}, onOpenSettings: {})
            let width = MinimumWindowFitTests.detailWidth
            let taken = NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 588)).width
            #expect(taken <= width, "\(taken) pt in \(width) pt")
        }
    }
}
