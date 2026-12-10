import Foundation
import MacUpdaterCore

/// The pills above the Odinstaluj list. "Nieużywane od 90 dni" and "Duże" use the Inventory's data
/// and its thresholds; an app whose data is unknown never matches either of them.
enum UninstallFilter: CaseIterable, Hashable {
    case all, unused, large

    /// Same thresholds as `InventoryAppActivity.isLargeAndUnused`.
    static let unusedAfter: TimeInterval = 90 * 24 * 60 * 60
    static let largerThanBytes: Int64 = 1_000_000_000

    /// What the Inventory has read so far; `nil` means that part has not been read yet.
    struct Evidence {
        var activity: [InstallationIdentity: InventoryAppActivity]?
        var footprints: [InstallationIdentity: InventoryFootprint]?
        var now: Date
    }

    enum Result: Equatable {
        case reading
        case apps([ApplicationInfo])
    }

    static var readingMessage: String { tr("Czytam dane aplikacji…") }

    var title: String {
        switch self {
        case .all: tr("Wszystkie")
        case .unused: tr("Nieużywane od 90 dni")
        case .large: tr("Duże")
        }
    }

    /// The apps the pill shows, or `.reading` while the data it needs has not been read, so an unread
    /// pill never looks like an empty list.
    func result(for apps: [ApplicationInfo], evidence: Evidence) -> Result {
        switch self {
        case .all:
            return .apps(apps)
        case .unused:
            guard let activity = evidence.activity else { return .reading }
            return .apps(apps.filter { Self.isUnused(activity[$0.installation]?.lastOpenedAt, now: evidence.now) })
        case .large:
            guard let footprints = evidence.footprints else { return .reading }
            return .apps(apps.filter { Self.isLarge(footprints[$0.installation]?.totalBytes) })
        }
    }

    private static func isUnused(_ lastOpenedAt: Date?, now: Date) -> Bool {
        guard let lastOpenedAt else { return false }
        return now.timeIntervalSince(lastOpenedAt) >= unusedAfter
    }

    private static func isLarge(_ bytes: Int64?) -> Bool {
        guard let bytes else { return false }
        return bytes > largerThanBytes
    }
}

extension UninstallFilter.Evidence {
    /// The pills' evidence from the Inventory's state. A first read that failed leaves every value
    /// unknown, so the pills list nothing instead of reading forever; a retry reads again.
    init(
        lastReadAt: Date?, readFailed: Bool,
        activity: [InstallationIdentity: InventoryAppActivity],
        footprints: [InstallationIdentity: InventoryFootprint]?, now: Date
    ) {
        let failedBeforeAnyRead = lastReadAt == nil && readFailed
        self.init(
            activity: lastReadAt != nil || failedBeforeAnyRead ? activity : nil,
            footprints: footprints ?? (failedBeforeAnyRead ? [:] : nil),
            now: now
        )
    }
}
