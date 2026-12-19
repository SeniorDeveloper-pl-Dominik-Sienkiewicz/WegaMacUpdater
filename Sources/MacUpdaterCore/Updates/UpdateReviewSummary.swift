import Foundation

public struct UpdateReviewSummary: Equatable, Sendable {
    public enum Protection: Equatable, Sendable {
        case checking, planned, unavailable
    }

    public struct Row: Equatable, Sendable {
        public let key: String
        public let size: DownloadSizeProbeResult?
        public let protection: Protection
        public let hasPriorBackup: Bool
        public let mayNeedRestart: Bool
        public let mayNeedAuthorization: Bool
        public let takeover: Bool

        public init(
            key: String, size: DownloadSizeProbeResult?, protection: Protection,
            hasPriorBackup: Bool = false, mayNeedRestart: Bool = false,
            mayNeedAuthorization: Bool = false, takeover: Bool = false
        ) {
            self.key = key
            self.size = size
            self.protection = protection
            self.hasPriorBackup = hasPriorBackup
            self.mayNeedRestart = mayNeedRestart
            self.mayNeedAuthorization = mayNeedAuthorization
            self.takeover = takeover
        }
    }

    private let rows: [Row]

    public init(rows: [Row]) {
        var seen = Set<String>()
        self.rows = rows.filter { seen.insert($0.key).inserted }
    }

    private var downloadSizes: [Int64] {
        rows.compactMap { row in
            guard case .known(let bytes) = row.size, bytes >= 0 else { return nil }
            return bytes
        }
    }

    public var knownBytes: Int64? {
        var total: Int64 = 0
        for size in downloadSizes {
            let (next, overflow) = total.addingReportingOverflow(size)
            guard !overflow else { return nil }
            total = next
        }
        return total
    }

    public var targetCount: Int { rows.count }
    public var knownDownloadCount: Int { downloadSizes.count }
    public var unknownDownloadCount: Int { targetCount - knownDownloadCount }
    public var plannedBackupCount: Int { rows.filter { $0.protection == .planned }.count }
    public var pendingBackupCount: Int { rows.filter { $0.protection == .checking }.count }
    public var unprotectedCount: Int { rows.filter { $0.protection == .unavailable }.count }
    public var priorBackupCount: Int { rows.filter(\.hasPriorBackup).count }
    public var restartCount: Int { rows.filter(\.mayNeedRestart).count }
    public var authorizationCount: Int { rows.filter(\.mayNeedAuthorization).count }
    public var takeoverCount: Int { rows.filter(\.takeover).count }

    /// The cached undo offers were validated by the journal. Restrict them to the
    /// same installation and retention window before describing previous versions.
    public static func hasPriorBackup(
        token: String, appPath: String?, updates: [UndoableUpdate], now: Date
    ) -> Bool {
        guard let appPath else { return false }
        return updates.contains { $0.token == token && $0.appPath == appPath && $0.expiresAt >= now }
    }
}
