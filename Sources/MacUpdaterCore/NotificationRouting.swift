import CryptoKit
import Foundation

/// OBS-02 — where a notification takes you when you click it.
///
/// Wega posts three kinds of notification — the agent's "updates available", the summary of an
/// unattended round, and the report of an interrupted update that recovery settled — and until
/// now clicking any of them did the system default: bring the app forward, to whatever screen
/// it happened to be showing. The card's last criterion is that a notification leads to *the
/// operation it is about*, because "Wega naprawiła przerwaną aktualizację" is only useful next
/// to the log line that says what it restored.
///
/// The destination is written into the notification's `userInfo` when it is posted and read
/// back when it is clicked, so this file is the whole contract between the two ends — and it
/// is pure, so both halves are testable without posting a real notification or clicking one.
public enum NotificationRouting {
    /// The `userInfo` key carrying the destination. Namespaced because `userInfo` is a shared
    /// dictionary the system also writes into.
    public static let destinationKey = "wega.notification.destination"

    /// What a posted notification carries so it can be routed later.
    public static func payload(for destination: SidebarSelection) -> [String: String] {
        [destinationKey: destination.rawValue]
    }

    /// The key of a manual installation contains a local path. Notification Center only
    /// needs a stable opaque reference that can be compared with the current result.
    public struct Target: Equatable, Sendable {
        fileprivate let digest: Data

        public init(key: String) {
            digest = Data(SHA256.hash(data: Data(key.utf8)))
        }

        fileprivate init?(encoded: String) {
            guard encoded.utf8.count == 44, let bytes = Data(base64Encoded: encoded),
                  bytes.count == SHA256.Digest.byteCount else { return nil }
            digest = bytes
        }
    }

    private static let targetKey = "wega.notification.update"

    public static func payload(forPendingKeys keys: [String]) -> [String: String] {
        var info = payload(for: pendingUpdatesDestination)
        if keys.count == 1, let key = keys.first {
            info[targetKey] = Target(key: key).digest.base64EncodedString()
        }
        return info
    }

    public static func target(from userInfo: [AnyHashable: Any]) -> Target? {
        guard destination(from: userInfo) == pendingUpdatesDestination,
              let value = userInfo[targetKey] as? String else { return nil }
        return Target(encoded: value)
    }

    /// The destination a clicked notification asks for, or `nil` when it carries none.
    ///
    /// `nil` is a real answer, not a failure: a notification posted by an older build is still
    /// sitting in Notification Center and will be delivered without a payload. The caller must
    /// then do what Wega always did — bring the window forward and change nothing — rather
    /// than guess a destination and move the user somewhere they did not ask to go.
    public static func destination(from userInfo: [AnyHashable: Any]) -> SidebarSelection? {
        guard let raw = userInfo[destinationKey] as? String else { return nil }
        return SidebarSelection(rawValue: raw)
    }

    /// Where the summary of an unattended round belongs.
    ///
    /// A clean round goes to the updates list — the thing that changed. A round with anything
    /// critical in it goes to the log instead, because a failed rollback or a changed publisher
    /// is a *reason*, and the reason is not on the list; it is in the log line underneath it.
    public static func destination(forBackgroundRound summary: UpdateRunSummary) -> SidebarSelection {
        summary.critical.isEmpty ? .updates(.all) : .logs
    }

    /// Where a recovery report belongs. Always the log: the notification says an interrupted
    /// update was settled, and what it did — restored, aborted, committed — exists only there.
    public static let recoveryDestination: SidebarSelection = .logs

    /// Where the agent's "updates available" belongs: the unfiltered updates list.
    public static let pendingUpdatesDestination: SidebarSelection = .updates(.all)
}
