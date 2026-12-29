import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

/// The rules of the plugin list: chip and filter of each result, order, what a row says and what
/// VoiceOver reads for it, and the sentences around the list.
@Suite("AI tools plugin list")
struct AIToolsPluginListTests {
    private typealias Text = AIToolsPluginListText

    private struct ResultCase {
        let comparison: AIToolsComparison
        let chip: AIToolsChip
        let filters: [AIToolsFilter]

        init(_ comparison: AIToolsComparison, _ chip: AIToolsChip, _ filters: [AIToolsFilter]) {
            self.comparison = comparison
            self.chip = chip
            self.filters = filters
        }
    }

    private static func plugin(
        _ name: String,
        catalog: String = "sample-tools",
        _ comparison: AIToolsComparison
    ) -> AIToolsPlugin {
        AIToolsSamples.plugin(name: name, catalog: catalog, comparison: comparison)
    }

    @Test("Every result has its chip and filter, and an older catalog needs no attention")
    func resultsChipsAndFilters() {
        let cases: [ResultCase] = [
            ResultCase(.newer, .newer, [.available, .all]),
            ResultCase(.notComparable(.versionsWithoutOrder), .cannotTell, [.attention, .all]),
            ResultCase(.noData(.catalogDamaged), .damagedCatalog, [.attention, .all]),
            ResultCase(.noData(.pluginNotInCatalog), .notDetermined, [.attention, .all]),
            ResultCase(.equal, .matches, [.all]),
            ResultCase(.older, .older, [.all]),
        ]
        for row in cases {
            let plugins = [Self.plugin("formatter", row.comparison)]
            #expect(AIToolsChip(row.comparison) == row.chip)
            #expect(AIToolsFilter.allCases.filter { !Text.plugins(plugins, in: $0).isEmpty } == row.filters)
        }
        let all = cases.enumerated().map { Self.plugin("plugin-\($0.offset)", $0.element.comparison) }
        #expect(AIToolsFilter.allCases == [.available, .attention, .all])
        #expect(AIToolsFilter.allCases.map { Text.plugins(all, in: $0).count } == [1, 3, 6])
    }

    @Test("Newer plugins come first, then those needing attention, each by name and then by catalog")
    func order() {
        let plugins = [
            Self.plugin("alpha", .equal),
            Self.plugin("beta", .older),
            Self.plugin("delta", .noData(.catalogDamaged)),
            Self.plugin("Charlie", .notComparable(.versionsWithoutOrder)),
            Self.plugin("zulu", .newer),
            Self.plugin("echo", catalog: "tools-b", .newer),
            Self.plugin("echo", catalog: "tools-a", .newer),
        ]
        let ordered = Text.plugins(plugins, in: .all).map { "\($0.displayName)@\($0.catalogName ?? "")" }
        #expect(ordered == [
            "echo@tools-a", "echo@tools-b", "zulu@sample-tools",
            "Charlie@sample-tools", "delta@sample-tools",
            "alpha@sample-tools", "beta@sample-tools",
        ])
    }

    @Test("A row shows both versions when newer, otherwise what is installed")
    func rowVersion() {
        let revision = "a1b2c3d4e5f6a7b8c9d0a1b2c3d4e5f6a7b8c9d0"
        func version(
            _ installed: String?,
            revision: String? = nil,
            _ comparison: AIToolsComparison,
            offered: AIToolsFact? = .version("1.9.0"),
            comparedBy: AIToolsComparedBy? = .version
        ) -> AIToolsRowVersion? {
            Text.version(of: AIToolsSamples.plugin(
                installedVersion: installed, installedRevision: revision, comparison: comparison,
                evidence: AIToolsSamples.evidence(offered: offered, comparedBy: comparedBy)))
        }
        withLanguage(.pl) {
            #expect(version("3.1.0", .newer, offered: .version("3.2.0"))
                == AIToolsRowVersion(installed: "3.1.0", newer: "3.2.0"))
            #expect(version("1.9.0", .equal) == AIToolsRowVersion(installed: "1.9.0", newer: nil))
            #expect(version(nil, revision: revision, .notComparable(.revisionAgainstVersion))
                == AIToolsRowVersion(installed: "a1b2c3d4e5f6", newer: nil))
            #expect(version(nil, .noData(.noVersionOnEitherSide), offered: nil)
                == AIToolsRowVersion(installed: "bez wersji", newer: nil))
            #expect(version("1.4.0", revision: revision, .equal, offered: .revision(revision), comparedBy: .revision)
                == AIToolsRowVersion(installed: "1.4.0", newer: nil))
            #expect(version("1.4.0", .noData(.entriesDifferInVersion), offered: nil) == nil)
        }
    }

    @Test("Only a plugin that is certainly turned off says so under its name")
    func turnedOff() {
        func detail(_ isEnabled: Bool?, id: AIToolsPluginID? = nil) -> String {
            Text.detail(of: AIToolsSamples.plugin(id: id, isEnabled: isEnabled))
        }
        withLanguage(.pl) {
            #expect(detail(false) == "sample-tools · wyłączony")
            #expect(detail(true) == "sample-tools")
            #expect(detail(nil) == "sample-tools")
            #expect(detail(false, id: .incomplete(text: "half", position: 0)) == "wyłączony")
        }
    }

    @Test("VoiceOver reads name, catalog, state and versions, a newer one in words")
    func spoken() {
        let newer = AIToolsSamples.plugin(
            name: "maister", catalog: "maister-plugins", installedVersion: "3.1.0", isEnabled: false,
            comparison: .newer, evidence: AIToolsSamples.evidence(offered: .version("3.2.0")))
        let equal = AIToolsSamples.plugin(name: "notes-sync", catalog: "example-tools", installedVersion: "1.2.0")
        let differing = AIToolsSamples.plugin(comparison: .noData(.entriesDifferInVersion))
        withLanguage(.pl) {
            #expect(Text.spoken(newer)
                == "maister, maister-plugins, wyłączony, Nowsza w katalogu, masz 3.1.0, w katalogu 3.2.0")
            #expect(Text.spoken(equal) == "notes-sync, example-tools, Zgodna z katalogiem, 1.2.0")
            #expect(Text.spoken(differing) == "formatter, sample-tools, Nie ustalono")
        }
        withLanguage(.en) {
            #expect(Text.spoken(newer)
                == "maister, maister-plugins, turned off, Newer in the catalog, you have 3.1.0, the catalog has 3.2.0")
            #expect(Text.spoken(equal) == "notes-sync, example-tools, Matches the catalog, 1.2.0")
        }
    }

    @Test("The sentence about scopes counts the others and names them projects only when all are")
    func scopes() {
        func result(_ count: Int, projectsOnly: Bool = true) -> AIToolsCheckResult {
            AIToolsSamples.result(otherScopeCount: count, otherScopesAreProjectsOnly: projectsOnly)
        }
        withLanguage(.pl) {
            #expect(Text.scopeSentence(result(0)) == "Pokazuję pluginy zainstalowane dla Ciebie.")
            #expect(Text.scopeSentence(result(3))
                == "Pokazuję pluginy zainstalowane dla Ciebie. 3 inne należą do projektów, więc ich tu nie ma.")
            #expect(Text.scopeSentence(result(3, projectsOnly: false))
                == "Pokazuję pluginy zainstalowane dla Ciebie. 3 inne mają inny zakres, więc ich tu nie ma.")
            #expect(Text.otherScopes(result(0), withoutList: false) == nil)
            #expect(Text.otherScopes(result(0), withoutList: true) == nil)
            #expect(Text.otherScopes(result(1), withoutList: true)
                == "1 inny należy do projektu, więc go tu nie pokazuję.")
            #expect(Text.otherScopes(result(5, projectsOnly: false), withoutList: true)
                == "5 innych ma inny zakres, więc ich tu nie pokazuję.")
        }
        withLanguage(.en) {
            #expect(Text.scopeSentence(result(1))
                == "I show the plugins installed for you. 1 other belongs to a project, so it is not here.")
        }
    }

    @Test("A filter without rows says why, and the whole list never does")
    func emptyFilter() {
        withLanguage(.pl) {
            #expect(AIToolsFilter.allCases.map(Text.emptyText) == [
                "Żaden plugin nie ma nowszej wersji w katalogu.", "Żaden plugin nie wymaga uwagi.", nil,
            ])
        }
        withLanguage(.en) {
            #expect(AIToolsFilter.allCases.map(Text.emptyText) == [
                "No plugin has a newer version in the catalog.", "No plugin needs attention.", nil,
            ])
        }
    }

    @Test("The line above the list says when the files were read, in Wega's language")
    func checkedLine() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Warsaw"))
        let date = AIToolsSamples.checkedAt
        withLanguage(.pl) {
            #expect(Text.checkedLine(date, now: date, calendar: calendar)
                == "Sprawdzono dziś, 11:14 · z plików Claude Code na tym Macu, bez połączenia z siecią")
        }
        withLanguage(.en) {
            #expect(Text.checkedLine(date, now: date, calendar: calendar)
                == "Checked today, 11:14\u{202F}AM · from Claude Code's files on this Mac, without a network connection")
        }
    }
}
