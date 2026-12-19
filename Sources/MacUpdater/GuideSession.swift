import SwiftUI
import Carbon
import MacUpdaterCore

@MainActor
final class GuideSession: ObservableObject {
    enum Outcome: String { case skipped, finished }

    static let shared = GuideSession(
        defaults: .standard,
        hasSnapshot: FileManager.default.fileExists(atPath: FileScanSnapshotIO.defaultFileURL.path),
        background: backgroundLaunch
    )

    static let backgroundLaunch: Bool = {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
            || event.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsServiceItem)) != nil
    }()

    private static let revisionKey = "wega.guide.revision"
    private static let outcomeKey = "wega.guide.outcome"
    private let defaults: UserDefaults
    private let version: Int
    let defersLaunchScan: Bool
    @Published private var requested: Bool
    @Published private(set) var offersReplay: Bool

    init(defaults: UserDefaults, hasSnapshot: Bool, background: Bool, version: Int = 1) {
        self.defaults = defaults
        self.version = version
        let previous = defaults.integer(forKey: Self.revisionKey)
        let priorKeys = [SidebarSelection.storageKey, "wega.activeTab", "wega.menubar.lastCheck",
                         "wega.menubar.interval", "wega.notifications.inAppAnswer"]
        let existing = hasSnapshot || previous > 0 || priorKeys.contains { defaults.object(forKey: $0) != nil }
        defersLaunchScan = !existing && !background
        requested = defersLaunchScan
        offersReplay = existing && previous < version
    }

    func shouldPresent(active: Bool, blocked: Bool) -> Bool { requested && active && !blocked }

    func request() { requested = true }

    func close(_ outcome: Outcome) {
        requested = false
        offersReplay = false
        defaults.set(max(version, defaults.integer(forKey: Self.revisionKey)), forKey: Self.revisionKey)
        defaults.set(outcome.rawValue, forKey: Self.outcomeKey)
    }

    func acceptScan(canScan: Bool) -> Bool {
        guard requested, canScan else { return false }
        close(.finished)
        return true
    }
}
