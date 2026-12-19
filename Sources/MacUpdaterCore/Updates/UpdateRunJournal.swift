import Foundation
import Synchronization

/// Only version labels observed on the machine belong here. A planned target version
/// does not establish which version actually arrived.
public struct UpdateJournalMetadata: Equatable, Sendable {
    public let previousVersion: String?
    public let installedVersion: String?
    public let operationID: UUID?

    public init(previousVersion: String? = nil, installedVersion: String? = nil, operationID: UUID? = nil) {
        self.previousVersion = previousVersion
        self.installedVersion = installedVersion
        self.operationID = operationID
    }
}

public enum UpdateHistoryRead: Equatable, Sendable {
    case loaded([UpdateJournalEntry])
    case unreadable
}

/// OBS-02 — one item's trip through update → validation → rollback, in a form that
/// survives a relaunch.
///
/// `ItemUpdateVerdict` already answers this for a *live* run, but it is an in-memory
/// enum that dies with the process: after a restart nothing in the app can say what the
/// last unattended round did, which is exactly the question a bug report has to answer.
/// This is its durable projection — deliberately narrower than the enum, because the
/// journal is written to be exported, and an exported record may carry no path, no
/// account name and no free-form tool output.
public struct UpdateJournalItem: Codable, Equatable, Sendable {
    /// Whether the package manager reported the install itself as done.
    public enum Phase: String, Codable, Sendable {
        /// The item cleared every phase it had to clear.
        case succeeded
        /// The package manager refused or errored — nothing was replaced.
        case executionFailed
        /// Installed, but the post-upgrade rescan could not confirm it.
        case unconfirmed
        /// Installed, and the rescan still reports it as outdated.
        case stillOutdated
        /// The new version failed validation and the previous one was restored.
        case rolledBack
        /// The new version failed validation and could **not** be restored.
        case rollbackFailed
        /// The publisher's Team ID changed — the upgrade is suspect whatever else happened.
        case publisherChanged
        /// The publisher changed and the previous trusted version was restored.
        case publisherChangedAndRolledBack
        /// The installed app already differed from the trusted baseline; no upgrade ran.
        case blockedBeforeUpgrade
    }

    /// The cask token / package name — never a filesystem path.
    public let name: String
    /// `cask`, `mas`, `npm`, `manual` — the source that owned the item.
    public let kind: String
    public let phase: Phase
    /// True when the item genuinely ended up on the new version.
    public let upgraded: Bool
    /// True when a rollback was attempted, whether or not it worked.
    public let rolledBack: Bool
    /// True when the publisher's Team ID changed. The Team IDs themselves are not
    /// recorded — the fact is the diagnostic; the values are the user's install identity.
    public let publisherChanged: Bool

    /// Local-only evidence. The diagnostics renderer deliberately omits these fields.
    public let previousVersion: String?
    public let installedVersion: String?
    public let operationID: UUID?
    public fileprivate(set) var restoredAt: Date?
    public fileprivate(set) var restoreFailedAt: Date?

    public init(
        name: String,
        kind: String,
        phase: Phase,
        upgraded: Bool,
        rolledBack: Bool,
        publisherChanged: Bool,
        previousVersion: String? = nil,
        installedVersion: String? = nil,
        operationID: UUID? = nil,
        restoredAt: Date? = nil,
        restoreFailedAt: Date? = nil
    ) {
        self.name = name
        self.kind = kind
        self.phase = phase
        self.upgraded = upgraded
        self.rolledBack = rolledBack
        self.publisherChanged = publisherChanged
        self.previousVersion = Self.versionLabel(previousVersion)
        self.installedVersion = upgraded && (phase == .succeeded || phase == .publisherChanged)
            ? Self.versionLabel(installedVersion) : nil
        self.operationID = operationID
        self.restoredAt = restoredAt
        self.restoreFailedAt = restoreFailedAt
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            name: fields.decode(String.self, forKey: .name),
            kind: fields.decode(String.self, forKey: .kind),
            phase: fields.decode(Phase.self, forKey: .phase),
            upgraded: fields.decode(Bool.self, forKey: .upgraded),
            rolledBack: fields.decode(Bool.self, forKey: .rolledBack),
            publisherChanged: fields.decode(Bool.self, forKey: .publisherChanged),
            previousVersion: fields.decodeIfPresent(String.self, forKey: .previousVersion),
            installedVersion: fields.decodeIfPresent(String.self, forKey: .installedVersion),
            operationID: fields.decodeIfPresent(UUID.self, forKey: .operationID),
            restoredAt: fields.decodeIfPresent(Date.self, forKey: .restoredAt),
            restoreFailedAt: fields.decodeIfPresent(Date.self, forKey: .restoreFailedAt)
        )
    }

    private static func versionLabel(_ raw: String?) -> String? {
        guard let raw, raw.utf8.count <= 96,
              raw.wholeMatch(of: /[vV]?[0-9][0-9A-Za-z.,+_~:-]*/) != nil else { return nil }
        return raw
    }
}

/// One upgrade run, as remembered after it finished.
public struct UpdateJournalEntry: Codable, Equatable, Sendable {
    public enum Trigger: String, Codable, Sendable {
        /// Started from the window by the user.
        case manual
        /// An unattended background round.
        case background
        /// Verified on disk after an update performed outside Wega.
        case external
    }

    public let finishedAt: Date
    public let trigger: Trigger
    public fileprivate(set) var items: [UpdateJournalItem]
    /// Whether the run hit macOS's App Management refusal — a run-level condition, not
    /// an item-level one.
    public let needsAppManagementPermission: Bool

    public init(
        finishedAt: Date,
        trigger: Trigger,
        items: [UpdateJournalItem],
        needsAppManagementPermission: Bool = false
    ) {
        self.finishedAt = finishedAt
        self.trigger = trigger
        self.items = items
        self.needsAppManagementPermission = needsAppManagementPermission
    }

    public var upgradedCount: Int { items.filter(\.upgraded).count }
    public var rollbackCount: Int { items.filter(\.rolledBack).count }
}

extension UpdateJournalEntry {
    /// Projects a finished run onto the durable record. The mapping is total: every
    /// `ItemUpdateVerdict` has exactly one phase, so a verdict added later fails to
    /// compile here rather than silently exporting as "succeeded".
    public init(summary: UpdateRunSummary, trigger: Trigger, finishedAt: Date,
                metadata: [String: UpdateJournalMetadata] = [:]) {
        self.init(
            finishedAt: finishedAt,
            trigger: trigger,
            items: summary.items.map { UpdateJournalItem(outcome: $0, metadata: metadata[$0.key]) },
            needsAppManagementPermission: summary.needsAppManagementPermission
        )
    }
}

extension UpdateJournalItem {
    init(outcome: ItemUpdateOutcome, metadata: UpdateJournalMetadata? = nil) {
        let phase = Phase(verdict: outcome.verdict)
        self.init(
            name: outcome.name,
            kind: String(describing: outcome.kind),
            phase: phase,
            upgraded: outcome.verdict.upgraded,
            rolledBack: phase.involvedRollback,
            publisherChanged: phase.involvedPublisherChange,
            previousVersion: metadata?.previousVersion,
            installedVersion: metadata?.installedVersion,
            operationID: metadata?.operationID
        )
    }
}

extension UpdateJournalItem.Phase {
    init(verdict: ItemUpdateVerdict) {
        switch verdict {
        case .succeeded:                              self = .succeeded
        case .publisherChanged:                       self = .publisherChanged
        case .publisherChangedAndRolledBack:          self = .publisherChangedAndRolledBack
        case .publisherMismatchBeforeUpgrade:         self = .blockedBeforeUpgrade
        case .notVerified:                            self = .unconfirmed
        case .stillOutdated:                          self = .stillOutdated
        case .rolledBack:                             self = .rolledBack
        case .executionFailed:                        self = .executionFailed
        case .executionFailedAfterRollback:           self = .rolledBack
        case .executionFailedAfterPublisherRollback:  self = .publisherChangedAndRolledBack
        case .executionFailedWithPublisherChange:     self = .publisherChanged
        case .rollbackFailed:                         self = .rollbackFailed
        }
    }

    var involvedRollback: Bool {
        switch self {
        case .rolledBack, .rollbackFailed, .publisherChangedAndRolledBack: return true
        case .succeeded, .executionFailed, .unconfirmed, .stillOutdated,
             .publisherChanged, .blockedBeforeUpgrade: return false
        }
    }

    var involvedPublisherChange: Bool {
        switch self {
        case .publisherChanged, .publisherChangedAndRolledBack, .blockedBeforeUpgrade: return true
        case .succeeded, .executionFailed, .unconfirmed, .stillOutdated,
             .rolledBack, .rollbackFailed: return false
        }
    }
}

/// Where the journal's bytes live. Injectable so the pure trimming/decoding rules can be
/// exercised without touching the user's Application Support directory.
public protocol UpdateJournalStorage: Sendable {
    func read() -> Data?
    func readHistoryData() throws -> Data?
    func write(_ data: Data) throws
}

extension UpdateJournalStorage {
    public func readHistoryData() throws -> Data? { read() }
}

/// OBS-02 — a bounded, append-only history of upgrade runs.
///
/// Bounded on purpose: an unbounded ledger of every run a machine ever performed is a
/// profile of the user's software habits, and none of it helps diagnose a failure that
/// happened this week. Only the most recent ``capacity`` runs are kept.
public struct UpdateRunJournal: Sendable {
    /// How many runs are retained. Enough to cover a couple of weeks of daily unattended
    /// rounds, small enough that the file stays a few kilobytes.
    public static let capacity = 40
    public static let didChange = Notification.Name("Wega.UpdateRunJournal.didChange")

    /// The window and the background agent instantiate separate handles to the same journal.
    private static let writer = Mutex(())
    private let storage: UpdateJournalStorage

    public init(storage: UpdateJournalStorage) {
        self.storage = storage
    }

    public init(fileURL: URL = UpdateRunJournal.defaultFileURL) {
        self.init(storage: FileUpdateJournalStorage(fileURL: fileURL))
    }

    /// `~/Library/Application Support/WegaMacUpdater/update-history.json`, alongside the
    /// scan snapshot it complements.
    public static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("WegaMacUpdater", isDirectory: true)
            .appendingPathComponent("update-history.json")
    }

    /// Every remembered run, oldest first. Fail-soft: an unreadable or corrupt journal
    /// reads as empty rather than throwing — a broken history may never block an export.
    public func entries() -> [UpdateJournalEntry] {
        guard case .loaded(let entries) = history() else { return [] }
        return entries
    }

    public func history() -> UpdateHistoryRead {
        do {
            guard let data = try storage.readHistoryData() else { return .loaded([]) }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return .loaded(Self.trimmed(try decoder.decode([UpdateJournalEntry].self, from: data)))
        } catch {
            return .unreadable
        }
    }

    /// Preserves an unreadable journal so a failed read cannot silently erase previous runs.
    @discardableResult
    public func record(_ entry: UpdateJournalEntry) -> [UpdateJournalEntry] {
        let result = Self.writer.withLock { _ -> (entries: [UpdateJournalEntry], saved: Bool) in
            guard case .loaded(let entries) = history() else { return ([], false) }
            let trimmed = Self.trimmed(entries + [entry])
            return persist(trimmed) ? (trimmed, true) : (entries, false)
        }
        if result.saved { notifyChange() }
        return result.entries
    }

    /// Records a user action independently of the original automatic validation outcome.
    /// A legacy or ambiguous item cannot be linked safely from the token alone.
    @discardableResult
    public func recordRestore(operationID: UUID, token: String, succeeded: Bool, at: Date = Date()) -> Bool {
        let saved = Self.writer.withLock { _ in
            guard case .loaded(var entries) = history() else { return false }
            var match: (Int, Int)?
            for (runIndex, run) in entries.enumerated() {
                for (index, item) in run.items.enumerated() where item.operationID == operationID && item.name == token && item.kind == "cask" {
                    guard match == nil else { return false }
                    match = (runIndex, index)
                }
            }
            guard let (run, item) = match, entries[run].items[item].restoredAt == nil else { return false }
            if succeeded {
                entries[run].items[item].restoredAt = at
            } else {
                entries[run].items[item].restoreFailedAt = at
            }
            return persist(entries)
        }
        if saved { notifyChange() }
        return saved
    }

    private func notifyChange() {
        guard let file = storage as? FileUpdateJournalStorage, file.fileURL == Self.defaultFileURL else { return }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    private func persist(_ entries: [UpdateJournalEntry]) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try storage.write(encoder.encode(entries))
            return true
        } catch {
            WegaLog.error(.app, "Nie udało się zapisać historii aktualizacji (kod \((error as NSError).code)).")
            return false
        }
    }

    static func trimmed(_ entries: [UpdateJournalEntry]) -> [UpdateJournalEntry] {
        entries.count <= capacity ? entries : Array(entries.suffix(capacity))
    }
}

/// SEC-09 permissions, applied to the journal for the same reason they are applied to the
/// log: it records what the machine installed, so it is owner-readable and nothing else.
struct FileUpdateJournalStorage: UpdateJournalStorage {
    let fileURL: URL

    func read() -> Data? { try? readHistoryData() }

    func readHistoryData() throws -> Data? {
        do {
            return try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    func write(_ data: Data) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)]
        )
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: fileURL.path
        )
    }
}
