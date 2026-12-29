import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

/// The sentence, the reasons and the rows of the plugin details say only what the check result holds.
@Suite("AI tools details")
struct AIToolsDetailsTests {
    private static let now = AIToolsSamples.checkedAt
    private static let revision = "a1b2c3d4e5f60718293a4b5c6d7e8f9012345678"
    private static let otherRevision = "9f8e7d6c5b4a39281706f5e4d3c2b1a098765432"

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func plugin(
        installed: String? = "1.4.0",
        installedRevision: String? = nil,
        comparison: AIToolsComparison,
        offered: AIToolsFact? = .version("1.4.0"),
        comparedBy: AIToolsComparedBy? = .version,
        catalogDate: Date? = AIToolsSamples.catalogDate,
        id: AIToolsPluginID? = nil
    ) -> AIToolsPlugin {
        AIToolsSamples.plugin(
            catalog: "example-tools",
            id: id,
            installedVersion: installed,
            installedRevision: installedRevision,
            comparison: comparison,
            evidence: AIToolsSamples.evidence(offered: offered, catalogDate: catalogDate, comparedBy: comparedBy))
    }

    private static func sentence(_ plugin: AIToolsPlugin, isCurrent: Bool = true) -> String {
        AIToolsDetailsText.sentence(for: plugin, result: AIToolsSamples.result(plugins: [plugin]),
                                    isCurrent: isCurrent, now: now, calendar: utc)
    }

    /// Newer, equal by version, equal by revision with and without a version, and older.
    private static func comparedPlugins(catalogDate: Date?) -> [AIToolsPlugin] {
        [
            plugin(installed: "3.1.0", comparison: .newer, offered: .version("3.2.0"), catalogDate: catalogDate),
            plugin(installed: "1.2.0", comparison: .equal, offered: .version("1.2.0"), catalogDate: catalogDate),
            plugin(installedRevision: revision, comparison: .equal, offered: .revision(revision),
                   comparedBy: .revision, catalogDate: catalogDate),
            plugin(installed: nil, installedRevision: revision, comparison: .equal, offered: .revision(revision),
                   comparedBy: .revision, catalogDate: catalogDate),
            plugin(installed: "0.9.0", comparison: .older, offered: .version("0.8.2"), catalogDate: catalogDate),
        ]
    }

    @Test("The sentence names the versions and the date of the catalog")
    func datedSentences() {
        withLanguage(.pl) {
            #expect(Self.comparedPlugins(catalogDate: AIToolsSamples.catalogDate).map { Self.sentence($0) } == [
                "Masz 3.1.0, a w katalogu z 11 gru 2026 jest 3.2.0.",
                "Masz 1.2.0, tyle samo co w katalogu z 11 gru 2026.",
                "Masz 1.4.0. Katalog z 11 gru 2026 podaje dla tego pluginu tylko rewizję, tę samą co Twoja.",
                "Masz rewizję a1b2c3d4e5f6, tę samą co w katalogu z 11 gru 2026.",
                "Masz 0.9.0, a w katalogu z 11 gru 2026 jest 0.8.2. Nie proponuję cofania wersji.",
            ])
        }
    }

    @Test("Without a readable catalog date the sentence leaves the date out")
    func undatedSentences() {
        withLanguage(.pl) {
            #expect(Self.comparedPlugins(catalogDate: nil).map { Self.sentence($0) } == [
                "Masz 3.1.0, a w katalogu jest 3.2.0.",
                "Masz 1.2.0, tyle samo co w katalogu.",
                "Masz 1.4.0. Katalog podaje dla tego pluginu tylko rewizję, tę samą co Twoja.",
                "Masz rewizję a1b2c3d4e5f6, tę samą co w katalogu.",
                "Masz 0.9.0, a w katalogu jest 0.8.2. Nie proponuję cofania wersji.",
            ])
        }
    }

    private struct ReasonCase {
        let plugin: AIToolsPlugin
        let text: String
    }

    private static let anotherRevisionText = "Ten plugin nie ma numeru wersji. W katalogu jest inna rewizja niż u Ciebie, "
        + "ale z samych rewizji nie widać, która jest nowsza."
    private static let anotherRevisionThanVersionedText = "Masz 1.4.0, a katalog podaje dla tego pluginu tylko rewizję, "
        + "inną niż Twoja. Nie widać z niej, która jest nowsza."
    private static let wholeCatalogText = " Rewizja dotyczy całego katalogu, więc sam plugin mógł się nie zmienić."

    private static func anotherRevision(installed: String?, coversWholeCatalog: Bool) -> AIToolsPlugin {
        plugin(installed: installed, installedRevision: revision,
               comparison: .notComparable(.anotherRevision(coversWholeCatalog: coversWholeCatalog)),
               offered: .revision(otherRevision), comparedBy: .revision)
    }

    private static func noData(_ reason: AIToolsNoDataReason, installed: String? = "1.4.0",
                               installedRevision: String? = nil, offered: AIToolsFact? = nil) -> AIToolsPlugin {
        plugin(installed: installed, installedRevision: installedRevision, comparison: .noData(reason),
               offered: offered, comparedBy: nil)
    }

    private static var comparisonReasons: [ReasonCase] {
        [
            ReasonCase(plugin: anotherRevision(installed: nil, coversWholeCatalog: true),
                       text: anotherRevisionText + wholeCatalogText),
            ReasonCase(plugin: anotherRevision(installed: nil, coversWholeCatalog: false), text: anotherRevisionText),
            ReasonCase(plugin: anotherRevision(installed: "1.4.0", coversWholeCatalog: true),
                       text: anotherRevisionThanVersionedText + wholeCatalogText),
            ReasonCase(plugin: anotherRevision(installed: "1.4.0", coversWholeCatalog: false),
                       text: anotherRevisionThanVersionedText),
            ReasonCase(plugin: plugin(comparison: .notComparable(.versionAgainstRevision), offered: .revision(revision),
                                      comparedBy: nil),
                       text: "Masz 1.4.0, a w katalogu jest rewizja a1b2c3d4e5f6. Nie umiem porównać wersji z rewizją."),
            ReasonCase(plugin: plugin(installed: nil, installedRevision: revision,
                                      comparison: .notComparable(.revisionAgainstVersion), comparedBy: nil),
                       text: "Masz rewizję a1b2c3d4e5f6, a w katalogu jest 1.4.0. Nie umiem porównać wersji z rewizją."),
            ReasonCase(plugin: plugin(installed: "2024-spring", comparison: .notComparable(.versionsWithoutOrder),
                                      offered: .version("2024-fall")),
                       text: "Masz 2024-spring, a w katalogu jest 2024-fall. Nie umiem powiedzieć, która jest nowsza."),
        ]
    }

    private static var missingDataReasons: [ReasonCase] {
        [
            ReasonCase(plugin: noData(.noVersionOnEitherSide, installed: nil),
                       text: "Ani plugin, ani katalog example-tools nie podaje wersji, więc nie mam czego porównać."),
            ReasonCase(plugin: noData(.catalogDamaged),
                       text: "Nie umiem odczytać katalogu example-tools. Widzę zainstalowaną wersję 1.4.0, "
                           + "ale nie wiem, czy jest nowsza."),
            ReasonCase(plugin: noData(.catalogDamaged, installed: nil, installedRevision: revision),
                       text: "Nie umiem odczytać katalogu example-tools, więc nie mam z czym porównać."),
            ReasonCase(plugin: noData(.catalogOutsideProfile),
                       text: "Katalog example-tools leży poza folderem ~/.claude, więc go nie otwieram i nie znam jego wersji."),
            ReasonCase(plugin: noData(.pluginNotInCatalog),
                       text: "W katalogu example-tools nie ma tego pluginu, więc nie mam z czym porównać."),
            ReasonCase(plugin: noData(.catalogUnknown),
                       text: "Claude Code nie zna katalogu example-tools, więc nie mam z czym porównać."),
            ReasonCase(plugin: noData(.catalogListDamaged),
                       text: "Nie umiem odczytać listy katalogów Claude Code, więc nie mam z czym porównać."),
            ReasonCase(plugin: noData(.pluginUnreadableInCatalog),
                       text: "Nie umiem odczytać tego pluginu w katalogu example-tools, więc nie mam z czym porównać."),
            ReasonCase(plugin: noData(.catalogStatesNothing),
                       text: "Masz 1.4.0, a katalog example-tools nie podaje wersji, więc nie mam z czym porównać."),
            ReasonCase(plugin: noData(.installedVersionUnknown, installed: nil, offered: .version("1.4.0")),
                       text: "Nie wiem, którą wersję masz. W katalogu jest 1.4.0."),
            ReasonCase(plugin: plugin(comparison: .noData(.incompleteEntry), offered: nil, comparedBy: nil,
                                      id: .incomplete(text: "broken", position: 0)),
                       text: "Wpis tego pluginu jest niepełny, więc nie wiem, skąd pochodzi."),
            ReasonCase(plugin: noData(.entriesDifferInVersion, installed: nil),
                       text: "Claude Code ma dla tego pluginu wpisy z różnymi wersjami, więc nie wiem, która działa."),
            ReasonCase(plugin: noData(.entriesDifferInRevision),
                       text: "Claude Code ma dla tego pluginu wpisy z różnymi rewizjami, więc nie wiem, która działa."),
        ]
    }

    @Test("Every attention reason is its own text with the names and versions in place")
    func attentionReasons() {
        withLanguage(.pl) {
            let cases = Self.comparisonReasons + Self.missingDataReasons
            #expect(cases.count == 20)
            for reason in cases {
                #expect(AIToolsDetailsText.reason(for: reason.plugin) == reason.text)
                #expect(Self.sentence(reason.plugin) == reason.text)
            }
        }
        withLanguage(.en) {
            #expect(Self.sentence(Self.noData(.catalogDamaged))
                == "I can't read the example-tools catalog. I see the installed version 1.4.0, "
                + "but I don't know whether there is a newer one.")
        }
    }

    @Test("The sentence about the whole catalog follows only a revision of the catalog copy")
    func wholeCatalogSentence() {
        let sentence = "The revision covers the whole catalog"
        withLanguage(.en) {
            for installed in [nil, "1.4.0"] {
                #expect(Self.sentence(Self.anotherRevision(installed: installed, coversWholeCatalog: true))
                    .contains(sentence))
                #expect(!Self.sentence(Self.anotherRevision(installed: installed, coversWholeCatalog: false))
                    .contains(sentence))
            }
        }
    }

    @Test("Over a previous result the sentence starts with the time of that result")
    func previousResult() {
        let plugin = Self.plugin(installed: "3.1.0", comparison: .newer, offered: .version("3.2.0"))
        withLanguage(.pl) {
            #expect(Self.sentence(plugin, isCurrent: false)
                == "Wynik z dziś, 10:14. Masz 3.1.0, a w katalogu z 11 gru 2026 jest 3.2.0.")
            #expect(Self.sentence(Self.noData(.catalogUnknown), isCurrent: false)
                .hasPrefix("Wynik z dziś, 10:14. Claude Code nie zna"))
        }
    }
}

// MARK: - Rows and refresh area

extension AIToolsDetailsTests {
    private static func rows(_ plugin: AIToolsPlugin, catalog: AIToolsCatalog?) -> [AIToolsDetailsRow] {
        AIToolsDetailsText.rows(for: plugin, catalog: catalog, checkedAt: now, now: now, calendar: utc)
    }

    @Test("The two version rows show what was compared, a revision with 12 characters")
    func versionRows() {
        let plugins = [
            Self.plugin(installed: "3.1.0", installedRevision: Self.revision, comparison: .newer,
                        offered: .version("3.2.0")),
            Self.plugin(installedRevision: Self.revision, comparison: .equal, offered: .revision(Self.revision),
                        comparedBy: .revision),
            Self.anotherRevision(installed: nil, coversWholeCatalog: false),
        ]
        withLanguage(.pl) {
            #expect(plugins.map { Self.rows($0, catalog: nil).prefix(2).map(\.value) } == [
                ["3.1.0", "3.2.0"],
                ["1.4.0 (a1b2c3d4e5f6)", "a1b2c3d4e5f6"],
                ["a1b2c3d4e5f6", "9f8e7d6c5b4a"],
            ])
        }
    }

    @Test("An unknown value says so in its row, and no row is left out")
    func unknownValues() {
        let known = Self.plugin(installed: "3.1.0", comparison: .newer, offered: .version("3.2.0"))
        let unknown = AIToolsSamples.plugin(
            id: .incomplete(text: "broken", position: 0), installedVersion: nil, isEnabled: nil,
            comparison: .noData(.incompleteEntry),
            evidence: AIToolsSamples.evidence(source: nil, offered: nil, catalogDate: nil, comparedBy: nil),
            contents: .unknown)
        withLanguage(.pl) {
            let labels = ["Zainstalowana", "W katalogu", "Katalog", "Źródło", "Katalog z dnia", "Zakres", "Stan",
                          "Auto-aktualizacja", "Sprawdzono"]
            let full = Self.rows(known, catalog: AIToolsSamples.catalog(name: "example-tools", autoUpdate: false))
            #expect(full.map(\.label) == labels)
            #expect(full.map(\.value) == [
                "3.1.0", "3.2.0", "example-tools", "github.com/example/sample-tools", "11 gru 2026, 18 dni temu",
                "Dla Ciebie, we wszystkich projektach", "Włączony", "Wyłączona", "dziś, 10:14",
            ])
            let empty = Self.rows(unknown, catalog: nil)
            #expect(empty.map(\.label) == labels)
            #expect(empty.map(\.value) == Array(repeating: "Nie ustalono", count: 8) + ["dziś, 10:14"])

            let folder = AIToolsSamples.catalog(source: nil, kind: .folder, autoUpdate: nil)
            let folderValues = Self.rows(known, catalog: folder).map(\.value)
            #expect(folderValues.dropFirst(3).first == "Folder na tym Macu")
            #expect(folderValues.dropFirst(7).first == "Nie ustalono")

            #expect(AIToolsDetailsText.contents(AIToolsContents(skills: 24, agents: 0, hooks: nil)) == [
                AIToolsDetailsRow(label: "Skille", value: "24"),
                AIToolsDetailsRow(label: "Agenci", value: "0"),
                AIToolsDetailsRow(label: "Hooki", value: "Nie ustalono"),
            ])
        }
    }

    @Test("The refresh area needs the plugin's catalog in the list just read")
    func refreshNeedsListedCatalog() {
        let catalog = AIToolsSamples.catalog(name: "example-tools")
        let result = AIToolsSamples.result(catalogs: [AIToolsSamples.catalog(), catalog])
        let listed = Self.plugin(comparison: .equal)
        let unlisted = AIToolsSamples.plugin(catalog: "gone-tools")
        let incomplete = AIToolsSamples.plugin(id: .incomplete(text: "broken", position: 0))

        #expect(AIToolsDetailsText.catalog(of: listed, in: result) == catalog)
        #expect(AIToolsDetailsText.catalog(of: unlisted, in: result) == nil)
        #expect(AIToolsDetailsText.catalog(of: incomplete, in: result) == nil)
    }
}
