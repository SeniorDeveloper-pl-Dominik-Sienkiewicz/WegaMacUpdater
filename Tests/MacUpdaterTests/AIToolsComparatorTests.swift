import Foundation
import MacUpdaterCore
import Testing

@Suite("Claude Code plugin comparison with the catalog")
struct AIToolsComparatorTests {

    private static let revision = "a1b2c3d4e5f6"
    private static let otherRevision = "0f9e8d7c6b5a"
    private static let digits = "123456789012"
    private static let catalogDate = Date(timeIntervalSince1970: 1_796_947_200)

    private struct Row {
        let label: String
        let installed: AIToolsInstalledFacts
        let offer: AIToolsCatalogOffer
        let expected: AIToolsComparison
    }

    private static func installed(_ version: String?, _ sha: String? = nil) -> AIToolsInstalledFacts {
        AIToolsInstalledFacts(version: version, gitCommitSha: sha)
    }

    private static func version(_ text: String) -> AIToolsCatalogOffer {
        .offers(.version(text), from: .pluginManifest)
    }

    private static func revision(_ text: String, from source: AIToolsEvidenceSource = .catalogRevision) -> AIToolsCatalogOffer {
        .offers(.revision(text), from: source)
    }

    private static func pair(_ installedText: String, _ offered: String, _ expected: AIToolsComparison) -> Row {
        Row(label: "\(installedText) → \(offered)", installed: installed(installedText), offer: version(offered), expected: expected)
    }

    private static func compare(
        _ entries: [AIToolsInstalledFacts],
        with offer: AIToolsCatalogOffer
    ) -> AIToolsComparedInstall {
        AIToolsComparator.compare(entries, with: offer, catalogDate: catalogDate)
    }

    private static func check(_ rows: [Row]) {
        for row in rows {
            #expect(compare([row.installed], with: row.offer).comparison == row.expected, "\(row.label)")
        }
    }

    // MARK: - the table

    @Test func eachPairOfCatalogAnswerAndInstallGivesItsOwnResult() {
        let anotherRevision = AIToolsComparison.notComparable(.anotherRevision(coversWholeCatalog: true))
        Self.check([
            Row(label: "same version", installed: Self.installed("1.4.0"), offer: Self.version("1.4.0"), expected: .equal),
            Row(label: "higher in the catalog", installed: Self.installed("1.4.0"), offer: Self.version("1.5.0"), expected: .newer),
            Row(label: "lower in the catalog", installed: Self.installed("0.9.0"), offer: Self.version("0.8.2"), expected: .older),
            Row(label: "one not readable", installed: Self.installed("1.4.0"), offer: Self.version("latest"),
                expected: .notComparable(.versionsWithoutOrder)),
            Row(label: "revision against version", installed: Self.installed(Self.revision), offer: Self.version("1.4.0"),
                expected: .notComparable(.revisionAgainstVersion)),
            Row(label: "neither against version", installed: Self.installed(nil), offer: Self.version("1.4.0"),
                expected: .noData(.installedVersionUnknown)),
            Row(label: "same revision", installed: Self.installed(Self.revision), offer: Self.revision(Self.revision), expected: .equal),
            Row(label: "another revision", installed: Self.installed(Self.revision), offer: Self.revision(Self.otherRevision),
                expected: anotherRevision),
            Row(label: "version against revision", installed: Self.installed("1.4.0"), offer: Self.revision(Self.revision),
                expected: .notComparable(.versionAgainstRevision)),
            Row(label: "neither against revision", installed: Self.installed(nil), offer: Self.revision(Self.revision),
                expected: .noData(.noVersionOnEitherSide)),
            Row(label: "version, catalog states nothing", installed: Self.installed("1.4.0"), offer: .nothing,
                expected: .noData(.catalogStatesNothing)),
            Row(label: "revision, catalog states nothing", installed: Self.installed(Self.revision), offer: .nothing,
                expected: .noData(.noVersionOnEitherSide)),
        ])

        let reasons: [AIToolsNoDataReason] = [
            .catalogDamaged, .catalogOutsideProfile, .pluginNotInCatalog, .catalogUnknown, .catalogListDamaged,
            .pluginUnreadableInCatalog,
        ]
        for reason in reasons {
            for installed in [Self.installed("1.4.0"), Self.installed(nil, Self.revision), Self.installed(nil)] {
                let result = Self.compare([installed], with: .unavailable(reason))
                #expect(result.comparison == .noData(reason), "\(reason)")
            }
        }
    }

    // MARK: - version and revision together

    @Test func recordedRevisionIsComparedWithARevisionFromAnyKindOfCatalog() {
        let installed = Self.installed("1.4.0", Self.revision)
        let sources: [(source: AIToolsEvidenceSource, coversWholeCatalog: Bool)] = [
            (.catalogEntryRevision, false), (.catalogEntryVersion, false), (.pluginManifest, false),
            (.catalogRevision, true),
        ]
        for row in sources {
            let same = Self.compare([installed], with: Self.revision(Self.revision, from: row.source))
            #expect(same.comparison == .equal, "\(row.source)")
            let other = Self.compare([installed], with: Self.revision(Self.otherRevision, from: row.source))
            let reason = AIToolsNotComparableReason.anotherRevision(coversWholeCatalog: row.coversWholeCatalog)
            #expect(other.comparison == .notComparable(reason), "\(row.source)")
        }
    }

    @Test func withAVersionOnBothSidesOnlyTheVersionsDecide() {
        // The catalog's answer is a version, so a recorded revision has nothing to outrank it with.
        for sha in [Self.revision, Self.otherRevision, nil] {
            let installed = Self.installed("1.4.0", sha)
            Self.check([
                Row(label: "equal \(sha ?? "-")", installed: installed, offer: Self.version("1.4.0"), expected: .equal),
                Row(label: "newer \(sha ?? "-")", installed: installed, offer: Self.version("1.4.1"), expected: .newer),
                Row(label: "older \(sha ?? "-")", installed: installed, offer: Self.version("1.3.9"), expected: .older),
            ])
        }
    }

    // MARK: - order of versions

    @Test func onlySemanticVersionsGetAnOrder() {
        let ordered = [
            Self.pair("1.9", "1.10", .newer),
            Self.pair("1.10.0", "1.9.0", .older),
            Self.pair("1.2", "1.2.0", .equal),
            Self.pair("1.2.0", "1.2.0+build.5", .equal),
            Self.pair("1.0.0-rc.1", "1.0.0", .newer),
            Self.pair("1.0.0", "1.0.0-rc.1", .older),
            Self.pair("1.0.0-alpha", "1.0.0-beta", .newer),
            Self.pair("2024-spring", "2024-spring", .equal),
        ]
        let unordered: [(installed: String, offered: String)] = [
            ("2024-spring", "2024-fall"),
            ("2024-01-15", "2024-03-01"),
            ("31.01.2024", "01.02.2024"),
            ("1.0", "stable"),
            ("v1.2.0", "1.3.0"),
            ("1.2.3.4", "1.2.3.5"),
            ("3", "4"),
            ("1.2.0+build.1", "1.2.0+build.2"),
            ("1.2-beta", "1.2"),
            ("-1.0.0", "2.0.0"),
            ("1.0.0-", "1.0.0"),
            ("1.0.0\n", "1.0.1"),
            ("99999999999999999999.0.0", "1.0.0"),
        ]
        Self.check(ordered)
        Self.check(unordered.flatMap { pair in
            [
                Self.pair(pair.installed, pair.offered, .notComparable(.versionsWithoutOrder)),
                Self.pair(pair.offered, pair.installed, .notComparable(.versionsWithoutOrder)),
            ]
        })
    }

    // MARK: - form of a revision

    @Test func twelveDigitsAreARevisionAndMatchTheStartOfForty() {
        let long = Self.digits + String(repeating: "c", count: 28)
        let another = AIToolsComparison.notComparable(.anotherRevision(coversWholeCatalog: true))
        Self.check([
            Row(label: "digits, same", installed: Self.installed(Self.digits), offer: Self.revision(Self.digits), expected: .equal),
            Row(label: "digits, not a lower version", installed: Self.installed(Self.digits), offer: Self.revision("123456789013"),
                expected: another),
            Row(label: "12 against 40", installed: Self.installed(Self.digits), offer: Self.revision(long), expected: .equal),
            Row(label: "40 against 12", installed: Self.installed(long), offer: Self.revision(Self.digits), expected: .equal),
            Row(label: "another 40", installed: Self.installed(Self.digits), offer: Self.revision(String(repeating: "c", count: 40)),
                expected: another),
        ])
    }

    @Test func letterCaseMakesNoOtherRevisionAndTheTextStaysAsStated() {
        let stated = (Self.revision + String(repeating: "c", count: 28)).uppercased()
        let entries = [Self.installed("1.4.0", Self.revision), Self.installed("1.4.0", stated)]

        let result = Self.compare(entries, with: Self.revision(Self.revision))

        #expect(result.comparison == .equal)
        #expect(result.installedRevision == stated)
    }

    // MARK: - missing values

    @Test func whatIsMissingDecidesTheReasonAndTwoMissingValuesAreNeverEqual() {
        let unknownOffer: AIToolsCatalogOffer = AIToolsFact.reading("unknown")
            .map { .offers($0, from: .catalogEntryVersion) } ?? .nothing
        let pathOffer: AIToolsCatalogOffer = AIToolsFact.reading("~/builds/1.4.0")
            .map { .offers($0, from: .catalogEntryVersion) } ?? .nothing
        Self.check([
            Row(label: "path installed", installed: Self.installed("/Users/anna/1.4.0"), offer: Self.version("1.4.0"),
                expected: .noData(.installedVersionUnknown)),
            Row(label: "path in the catalog", installed: Self.installed("1.4.0"), offer: pathOffer,
                expected: .noData(.catalogStatesNothing)),
            Row(label: "unknown installed", installed: Self.installed("unknown"), offer: Self.version("1.4.0"),
                expected: .noData(.installedVersionUnknown)),
            Row(label: "empty installed", installed: Self.installed(""), offer: Self.version("1.4.0"),
                expected: .noData(.installedVersionUnknown)),
            Row(label: "unknown in the catalog", installed: Self.installed("1.4.0"), offer: unknownOffer,
                expected: .noData(.catalogStatesNothing)),
            Row(label: "unknown on both", installed: Self.installed("unknown"), offer: unknownOffer,
                expected: .noData(.noVersionOnEitherSide)),
            Row(label: "nothing on both", installed: Self.installed(nil), offer: .nothing,
                expected: .noData(.noVersionOnEitherSide)),
        ])
        #expect(Self.compare([], with: .nothing).comparison == .noData(.noVersionOnEitherSide))
    }

    // MARK: - several entries

    @Test func severalEntriesThatDisagreeDoNotSettleAVersion() {
        let one = Self.installed("1.4.0", Self.revision)
        let offers: [AIToolsCatalogOffer] = [Self.version("1.5.0"), .nothing, .unavailable(.catalogDamaged)]
        for offer in offers {
            for second in [Self.installed("1.5.0", Self.revision), Self.installed(nil, Self.revision)] {
                for entries in [[one, second], [second, one]] {
                    let result = Self.compare(entries, with: offer)
                    #expect(result.comparison == .noData(.entriesDifferInVersion), "\(offer)")
                    #expect(result.installedVersion == nil, "\(offer)")
                    #expect(result.installedRevision == Self.revision, "\(offer)")
                }
            }
        }

        // One version, revisions that differ: in one entry only counts too.
        for second in [Self.installed("1.4.0", Self.otherRevision), Self.installed("1.4.0")] {
            for entries in [[one, second], [second, one]] {
                let byVersion = Self.compare(entries, with: Self.version("1.5.0"))
                #expect(byVersion.comparison == .newer)
                #expect(byVersion.installedVersion == "1.4.0")
                #expect(byVersion.installedRevision == nil)
                for offer in [Self.revision(Self.revision), .nothing, .unavailable(.catalogDamaged)] {
                    let result = Self.compare(entries, with: offer)
                    #expect(result.comparison == .noData(.entriesDifferInRevision), "\(offer)")
                    #expect(result.installedVersion == "1.4.0", "\(offer)")
                    #expect(result.installedRevision == nil, "\(offer)")
                }
            }
        }

        let versionless = [Self.installed(Self.revision), Self.installed(Self.otherRevision)]
        #expect(Self.compare(versionless, with: Self.version("1.5.0")).comparison == .noData(.entriesDifferInRevision))

        // The same revision written short and long is no difference.
        let long = Self.revision + String(repeating: "c", count: 28)
        let agreeing = [Self.installed("1.4.0", Self.revision), Self.installed("1.4.0", long)]
        let agreed = Self.compare(agreeing, with: Self.revision(long))
        #expect(agreed.comparison == .equal)
        #expect(agreed.installedRevision == long)
    }

    // MARK: - evidence

    @Test func evidenceNamesTheSourceTheOfferedValueTheDateAndWhatWasCompared() {
        struct Case {
            let installed: AIToolsInstalledFacts
            let offer: AIToolsCatalogOffer
            let comparedBy: AIToolsComparedBy?
        }
        let both = Self.installed("1.4.0", Self.revision)
        let cases = [
            Case(installed: both, offer: Self.version("1.5.0"), comparedBy: .version),
            Case(installed: both, offer: .offers(.version("1.4.0"), from: .catalogEntryVersion), comparedBy: .version),
            Case(installed: both, offer: Self.version("latest"), comparedBy: .version),
            Case(installed: both, offer: Self.revision(Self.revision), comparedBy: .revision),
            Case(installed: both, offer: Self.revision(Self.otherRevision, from: .catalogEntryRevision), comparedBy: .revision),
            Case(installed: Self.installed("1.4.0"), offer: Self.revision(Self.revision), comparedBy: nil),
            Case(installed: Self.installed(Self.revision), offer: Self.version("1.5.0"), comparedBy: nil),
            Case(installed: Self.installed(nil), offer: Self.version("1.5.0"), comparedBy: nil),
            Case(installed: both, offer: .nothing, comparedBy: nil),
            Case(installed: both, offer: .unavailable(.pluginNotInCatalog), comparedBy: nil),
        ]
        for row in cases {
            var source: AIToolsEvidenceSource?
            var offered: AIToolsFact?
            if case .offers(let fact, let from) = row.offer {
                source = from
                offered = fact
            }
            let expected = AIToolsEvidence(source: source, offered: offered, catalogDate: Self.catalogDate, comparedBy: row.comparedBy)
            #expect(Self.compare([row.installed], with: row.offer).evidence == expected, "\(row.offer)")
        }
        let undated = AIToolsComparator.compare([both], with: Self.version("1.5.0"), catalogDate: nil)
        #expect(undated.evidence.catalogDate == nil)
        #expect(undated.installedVersion == "1.4.0")
        #expect(undated.installedRevision == Self.revision)
    }
}
