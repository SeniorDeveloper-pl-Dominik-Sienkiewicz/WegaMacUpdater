import Foundation

public extension UpdatePlanner {
    /// Uses verified cask ownership and comparable versions to show one offer per installation.
    /// Raw source results stay intact; the selected row keeps its original version and action.
    /// Shared-package updates and incomparable versions remain separate offers.
    static func reconciledUpdates(
        items: [OutdatedItem], manual: [ManualOutdatedApp]
    ) -> (items: [OutdatedItem], manual: [ManualOutdatedApp]) {
        let casks = Dictionary(items.filter { $0.kind == .cask }.map { ($0.name, $0) },
                               uniquingKeysWith: { first, _ in first })
        var replacedCasks = Set<String>()
        var replacedManual = Set<Int>()
        for (index, vendor) in manual.enumerated() {
            guard vendor.origin == .brew, let token = vendor.caskPolicyToken, let cask = casks[token] else { continue }
            switch vendorVersionOrder(vendor, caskVersion: cask.to) {
            case .orderedSame, .orderedDescending: replacedCasks.insert(cask.key)
            case .orderedAscending: replacedManual.insert(index)
            case .unknown: break
            }
        }
        return (
            items.filter { !replacedCasks.contains($0.key) },
            manual.enumerated().filter { !replacedManual.contains($0.offset) }.map(\.element)
        )
    }
}

extension UpdatePlanner {
    static func vendorVersionOrder(_ vendor: ManualOutdatedApp, caskVersion: String?) -> VersionOrder {
        guard comparableFeed(vendor), let vendorVersion = vendor.availableVersion, let caskVersion else { return .unknown }
        // A bare build counter is not a release. Sparkle can supply both as "release (build)".
        if let target = vendor.completionRequirement, target.field == .buildVersion,
           vendor.explicitRelease != vendorVersion, !vendorVersion.hasSuffix(" (\(target.version))") { return .unknown }
        // The shared tolerant parser can ignore opaque components. Only complete numeric
        // release/build encodings justify hiding another source's offer.
        let numericVersion = #"^\d+(?:\.\d+)*(?:[,+]\d+(?:\.\d+)*|-\d+| \(\d+\))?$"#
        guard vendorVersion.range(of: numericVersion, options: .regularExpression) != nil,
              caskVersion.range(of: numericVersion, options: .regularExpression) != nil else { return .unknown }
        let order = compareVersions(vendorVersion, caskVersion, scheme: .buildNumbered)
        // A cask build the vendor does not state could be later than the vendor's offer; a
        // vendor build the cask does not state only refines the release the cask names.
        if order == .orderedSame, hasExplicitBuild(caskVersion), !hasExplicitBuild(vendorVersion) { return .unknown }
        return order
    }

    private static func hasExplicitBuild(_ version: String) -> Bool {
        version.contains(where: { ",+- (".contains($0) }) || version.split(separator: ".").count > 3
    }

    /// Scan results arrive in arbitrary order. A stable starting order keeps an
    /// incomparable third offer from changing the winner between identical scans.
    static func preferredOffer(in offers: [ManualOutdatedApp]) -> ManualOutdatedApp? {
        let ranked = offers.sorted {
            let lhs = ($0.source.priority, $0.source.badgeLabel, $0.availableVersion ?? "")
            let rhs = ($1.source.priority, $1.source.badgeLabel, $1.availableVersion ?? "")
            return lhs < rhs
        }
        if let retry = ranked.first(where: { $0.rolledBack }) { return retry }
        return ranked.reduce(nil as ManualOutdatedApp?) { winner, candidate in
            guard let winner else { return candidate }
            if case .cask = winner.source {
                return vendorVersionOrder(candidate, caskVersion: winner.availableVersion) == .orderedAscending
                    ? winner : candidate
            }
            if case .cask = candidate.source {
                return vendorVersionOrder(winner, caskVersion: candidate.availableVersion) == .orderedDescending
                    ? winner : candidate
            }
            return feedOrder(winner, candidate) == .orderedDescending ? winner : candidate
        }
    }

    private static func feedOrder(_ first: ManualOutdatedApp, _ second: ManualOutdatedApp) -> VersionOrder {
        guard comparableFeed(first), comparableFeed(second) else { return .unknown }
        let left = first.completionRequirement
        let right = second.completionRequirement
        let scheme = left?.scheme ?? .buildNumbered
        guard (left?.field ?? .shortVersion) == (right?.field ?? .shortVersion),
              scheme == (right?.scheme ?? .buildNumbered) else { return .unknown }
        if let left, let right, scheme != .buildNumbered || left.field == .buildVersion {
            return compareVersions(left.version, right.version, scheme: scheme)
        }
        return vendorVersionOrder(first, caskVersion: second.availableVersion)
    }

    private static func comparableFeed(_ item: ManualOutdatedApp) -> Bool {
        guard item.completionRequirement?.field != .sharedPackage else { return false }
        switch item.source {
        case .wega, .mas, .obsidian, .cask: return false
        default: return true
        }
    }
}
