import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Odinstaluj selection summary")
struct UninstallSelectionSummaryTests {
    /// `InventoryFootprint` has no public initialiser; its Codable form is the way in from this target.
    private static func bundleOnly(_ bytes: Int64?) -> InventoryFootprint {
        let json = #"{"bundleBytes":\#(bytes.map(String.init) ?? "null"),"includesLibrary":false}"#
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(InventoryFootprint.self, from: Data(json.utf8))
    }

    private static func app(_ name: String) -> ApplicationInfo {
        ApplicationInfo(path: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleIdentifier: "test.\(name)",
                        version: "1", installDate: nil, updateDate: nil, isManagedByBrew: false)
    }

    private static func footprints(_ sizes: [(ApplicationInfo, Int64?)]) -> [InstallationIdentity: InventoryFootprint] {
        Dictionary(uniqueKeysWithValues: sizes.map {
            ($0.0.installation, bundleOnly($0.1))
        })
    }

    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    @Test func theCountAgreesWithTheNumberAndTheTotalIsTheSumInBothLanguages() {
        let a = Self.app("A"), b = Self.app("B"), c = Self.app("C")
        let sizes = Self.footprints([(a, 1_000_000), (b, 2_000_000), (c, 4_000_000)])
        let total = Self.size(7_000_000)
        func text(_ chosen: [ApplicationInfo]) -> String { UninstallSelectionSummary(selected: chosen, footprints: sizes).text }
        #expect(withLanguage(.pl) { text([a]) } == "Zaznaczona 1 aplikacja · razem \(Self.size(1_000_000))")
        #expect(withLanguage(.pl) { text([a, b]) } == "Zaznaczone 2 aplikacje · razem \(Self.size(3_000_000))")
        #expect(withLanguage(.pl) { text([a, b, c]) } == "Zaznaczone 3 aplikacje · razem \(total)")
        #expect(withLanguage(.en) { text([a]) } == "1 app selected · total \(Self.size(1_000_000))")
        #expect(withLanguage(.en) { text([a, b, c]) } == "3 apps selected · total \(total)")
        let many = (0..<5).map { Self.app("M\($0)") }
        #expect(withLanguage(.pl) { UninstallSelectionSummary(selected: many, footprints: nil).text } == "Zaznaczone 5 aplikacji")
    }

    @Test func anUnknownSizeTurnsTheTotalIntoALowerBound() {
        let a = Self.app("A"), b = Self.app("B"), c = Self.app("C")
        let sizes = Self.footprints([(a, 1_000_000), (b, nil)])
        let summary = UninstallSelectionSummary(selected: [a, b, c], footprints: sizes)
        #expect(summary.total == .atLeast(1_000_000))
        #expect(withLanguage(.pl) { summary.text } == "Zaznaczone 3 aplikacje · razem co najmniej \(Self.size(1_000_000))")
        #expect(withLanguage(.en) { summary.text } == "3 apps selected · total at least \(Self.size(1_000_000))")
    }

    @Test func noTotalIsShownWhenNoSelectedSizeIsKnown() {
        let a = Self.app("A"), b = Self.app("B")
        let unmeasured = UninstallSelectionSummary(selected: [a, b], footprints: nil)
        #expect(unmeasured.total == .unknown)
        #expect(withLanguage(.pl) { unmeasured.text } == "Zaznaczone 2 aplikacje")
        let unknown = UninstallSelectionSummary(selected: [a], footprints: Self.footprints([(a, nil), (b, 5)]))
        #expect(withLanguage(.en) { unknown.text } == "1 app selected")
    }

    @Test func nothingSelectedCountsZeroWithoutATotal() {
        let summary = UninstallSelectionSummary(selected: [], footprints: [:])
        #expect(withLanguage(.pl) { summary.text } == "Zaznaczone 0 aplikacji")
        #expect(withLanguage(.en) { summary.text } == "0 apps selected")
    }
}
