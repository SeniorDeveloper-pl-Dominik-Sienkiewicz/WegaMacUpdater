import MacUpdaterCore

/// The "Stan" ordering of the app inventory: what needs a look first, what is settled last.
enum InventoryStatusOrder {
    static let sequence: [InstallationCheckStatus] =
        [.updateAvailable, .failed, .stale, .notChecked, .noSource, .excluded, .current]

    static func rank(_ status: InstallationCheckStatus) -> Int {
        sequence.firstIndex(of: status) ?? sequence.count
    }

    /// Descending reverses the operands, as `InventorySort` does, so equal statuses stay in name
    /// order both ways and the predicate stays a strict weak ordering. An app with no entry in
    /// `statuses` counts as not checked; ties then fall back to the installation identity.
    static func comparator(
        ascending: Bool, statuses: [InstallationIdentity: InstallationCheckStatus]
    ) -> (ApplicationInfo, ApplicationInfo) -> Bool {
        { lhs, rhs in
            let (first, second) = ascending ? (lhs, rhs) : (rhs, lhs)
            let firstRank = rank(statuses[first.installation] ?? .notChecked)
            let secondRank = rank(statuses[second.installation] ?? .notChecked)
            if firstRank != secondRank { return firstRank < secondRank }
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return lhs.installation < rhs.installation
        }
    }
}
