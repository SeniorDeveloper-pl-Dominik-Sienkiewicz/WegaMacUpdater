import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Odinstaluj filter pills")
struct UninstallFilterTests {
    private static let now = Date(timeIntervalSince1970: 1_780_000_000)
    private static let day: TimeInterval = 24 * 60 * 60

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

    private static func activity(_ opened: Date?) -> InventoryAppActivity { InventoryAppActivity(lastOpenedAt: opened, protection: nil) }

    private static func footprint(_ bytes: Int64?) -> InventoryFootprint {
        bundleOnly(bytes)
    }

    private static func evidence(
        opened: KeyValuePairs<ApplicationInfo, Date?> = [:], sizes: KeyValuePairs<ApplicationInfo, Int64?> = [:], read: Bool = true
    ) -> UninstallFilter.Evidence {
        var activities: [InstallationIdentity: InventoryAppActivity] = [:]
        for (app, date) in opened { activities[app.installation] = activity(date) }
        var footprints: [InstallationIdentity: InventoryFootprint] = [:]
        for (app, bytes) in sizes { footprints[app.installation] = footprint(bytes) }
        return .init(activity: read ? activities : nil, footprints: read ? footprints : nil, now: now)
    }

    private static func apps(_ filter: UninstallFilter, _ list: [ApplicationInfo], _ evidence: UninstallFilter.Evidence) -> [String]? {
        guard case .apps(let found) = filter.result(for: list, evidence: evidence) else { return nil }
        return found.map(\.name)
    }

    @Test func theNinetyDayBoundaryMatchesTheInventoryRule() {
        let fresh = Self.app("Fresh"), edge = Self.app("Edge")
        let evidence = Self.evidence(opened: [
            fresh: Self.now.addingTimeInterval(-(90 * Self.day - 3600)),
            edge: Self.now.addingTimeInterval(-90 * Self.day),
        ])
        #expect(Self.apps(.unused, [fresh, edge], evidence) == ["Edge"])
        for app in [fresh, edge] {
            let inInventory = evidence.activity?[app.installation]?.isLargeAndUnused(bytes: 2_000_000_000, now: Self.now) == true
            #expect(inInventory == (Self.apps(.unused, [app], evidence) == [app.name]))
        }
    }

    @Test func anUnknownLastOpenedTimeIsNeverUnused() {
        let unknown = Self.app("Unknown"), unindexed = Self.app("Unindexed")
        let evidence = Self.evidence(opened: [unknown: nil])
        #expect(Self.apps(.unused, [unknown, unindexed], evidence) == [])
    }

    @Test func theOneGigabyteBoundaryMatchesTheInventoryRule() {
        let exact = Self.app("Exact"), over = Self.app("Over")
        let old = Self.now.addingTimeInterval(-365 * Self.day)
        let evidence = Self.evidence(opened: [exact: old, over: old], sizes: [exact: 1_000_000_000, over: 1_000_000_001])
        #expect(Self.apps(.large, [exact, over], evidence) == ["Over"])
        for app in [exact, over] {
            let inInventory = evidence.activity?[app.installation]?.isLargeAndUnused(
                bytes: evidence.footprints?[app.installation]?.totalBytes, now: Self.now
            ) == true
            #expect(inInventory == (Self.apps(.large, [app], evidence) == [app.name]))
        }
    }

    @Test func anUnknownSizeIsNeverLarge() {
        let unknown = Self.app("Unknown"), unmeasured = Self.app("Unmeasured")
        let evidence = Self.evidence(sizes: [unknown: nil])
        #expect(Self.apps(.large, [unknown, unmeasured], evidence) == [])
    }

    @Test func aPillWhoseDataIsNotReadYetReportsTheReadingStateInsteadOfAnEmptyList() {
        let list = [Self.app("A")]
        let unread = Self.evidence(read: false)
        #expect(UninstallFilter.unused.result(for: list, evidence: unread) == .reading)
        #expect(UninstallFilter.large.result(for: list, evidence: unread) == .reading)
        #expect(UninstallFilter.all.result(for: list, evidence: unread) == .apps(list))
        let activityOnly = UninstallFilter.Evidence(activity: [:], footprints: nil, now: Self.now)
        #expect(UninstallFilter.unused.result(for: list, evidence: activityOnly) == .apps([]))
        #expect(UninstallFilter.large.result(for: list, evidence: activityOnly) == .reading)
    }

    @Test func aFailedFirstReadLeavesThePillsEmptyInsteadOfReadingForever() {
        let list = [Self.app("A")]
        let failed = UninstallFilter.Evidence(lastReadAt: nil, readFailed: true, activity: [:], footprints: nil, now: Self.now)
        #expect(UninstallFilter.unused.result(for: list, evidence: failed) == .apps([]))
        #expect(UninstallFilter.large.result(for: list, evidence: failed) == .apps([]))
        let stillReading = UninstallFilter.Evidence(lastReadAt: nil, readFailed: false, activity: [:], footprints: nil, now: Self.now)
        #expect(UninstallFilter.unused.result(for: list, evidence: stillReading) == .reading)
        #expect(UninstallFilter.large.result(for: list, evidence: stillReading) == .reading)
        let measuring = UninstallFilter.Evidence(lastReadAt: Self.now, readFailed: true, activity: [:], footprints: nil, now: Self.now)
        #expect(UninstallFilter.unused.result(for: list, evidence: measuring) == .apps([]))
        #expect(UninstallFilter.large.result(for: list, evidence: measuring) == .reading)
    }

    @Test func thePillTitlesAreLocalised() {
        #expect(withLanguage(.pl) { UninstallFilter.allCases.map(\.title) } == ["Wszystkie", "Nieużywane od 90 dni", "Duże"])
        #expect(withLanguage(.en) { UninstallFilter.allCases.map(\.title) } == ["All", "Unused for 90 days", "Large"])
        #expect(withLanguage(.pl) { UninstallFilter.readingMessage } == "Czytam dane aplikacji…")
        #expect(withLanguage(.en) { UninstallFilter.readingMessage } == "Reading app data…")
    }
}
