import Foundation
import MacUpdaterCore

struct InventoryLayout: Equatable {
    static let storageKey = "wega.inventory.layout.v1"
    var density: TableDensity = .comfortable
    var showVersion = true
    var showBundleID = false
    var statusWidth: CGFloat = 156
    var versionWidth: CGFloat = 78
    var order: InventoryView.Order = .key(.name)
    var ascending = true

    init() {}

    init(saved: String) {
        let parts = saved.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 7, let density = TableDensity(rawValue: parts[0]),
              let version = Bool(parts[1]), let bundleID = Bool(parts[2]),
              let stateWidth = Double(parts[3]), stateWidth.isFinite,
              let versionWidth = Double(parts[4]), versionWidth.isFinite,
              let ascending = Bool(parts[6]) else { return }
        if let key = InventorySortKey(rawValue: parts[5]) {
            order = .key(key)
        } else if parts[5] == "status" {
            order = .status
        } else { return }
        self.density = density
        showVersion = version
        showBundleID = bundleID
        statusWidth = min(320, max(120, stateWidth))
        self.versionWidth = min(240, max(64, versionWidth))
        self.ascending = ascending
    }

    var saved: String {
        let key: String
        switch order {
        case .status: key = "status"
        case .key(let value): key = value.rawValue
        }
        return [density.rawValue, String(showVersion), String(showBundleID), String(Double(statusWidth)),
                String(Double(versionWidth)), key, String(ascending)].joined(separator: "|")
    }

    struct Columns {
        let status: CGFloat
        let version: CGFloat
        let stacked: Bool
    }

    func columns(width: CGFloat) -> Columns {
        // Reserve the action cell, a readable name, and the three inter-column gaps.
        let budget = width - 300
        let minimumVersion: CGFloat = showVersion ? 64 : 0
        guard budget >= 120 + minimumVersion else {
            return Columns(status: 0, version: 0, stacked: true)
        }
        let status = min(max(statusWidth, 120), 320, budget - minimumVersion)
        let version = showVersion ? min(max(versionWidth, 64), 240, budget - status) : 0
        return Columns(status: status, version: version, stacked: false)
    }

    mutating func resize(_ column: InventoryView.Order, delta: CGFloat, width: CGFloat) {
        let visible = columns(width: width)
        guard !visible.stacked, delta.isFinite else { return }
        if column == .status {
            statusWidth = min(320, width - 300 - visible.version, max(120, visible.status - delta))
        } else if column == .key(.version), showVersion {
            versionWidth = min(240, width - 300 - visible.status, max(64, visible.version - delta))
        }
    }
}
