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
}
