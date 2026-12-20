import Foundation

package enum CheckAge {
    case unknown, overdue, recent
    package init(lastSuccess: Date?, now: Date) {
        guard let lastSuccess, lastSuccess <= now else { self = .unknown; return }
        self = now.timeIntervalSince(lastSuccess) >= 30 * 86_400 ? .overdue : .recent
    }
}

package struct InventoryHealth {
    package let total, overdue, unknown, attention, available, current, excluded: Int

    package init(rows: [(InstallationCheckStatus, CheckAge)]) {
        total = rows.count
        overdue = rows.count { $0.1 == .overdue }
        unknown = rows.count { $0.1 == .unknown }
        attention = rows.count { $0.0.needsAttention }
        available = rows.count { $0.0 == .updateAvailable }
        current = rows.count { $0.0 == .current }
        excluded = rows.count { $0.0 == .excluded }
    }
}
