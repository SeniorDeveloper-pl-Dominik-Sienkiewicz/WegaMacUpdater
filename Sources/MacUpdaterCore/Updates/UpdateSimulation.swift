package struct UpdateSimulation {
    package enum Tier: CaseIterable {
        case lower, protectedUnknown, unknown, limited, high
    }

    package struct Group {
        package let tier: Tier
        package let items: [OutdatedItem]
        package let commands: [UpdateCommand]
    }

    package let groups: [Group]

    package init(targets: [OutdatedItem], protection: [String: RollbackProtection.Verdict],
                 downloads: [String: CaskDownloadInfo], risks: [String: UpdateRisk]) {
        let grouped = Dictionary(grouping: targets) { item -> Tier in
            guard item.kind == .cask else { return .unknown }
            let rollback = protection[item.name]
            let checksum = caskChecksumSignal(token: item.name, downloads: downloads)
            let risk = risks[item.key] ?? UpdateRisk.assess(nil, nil, checksum, rollback)
            switch risk {
            case .high: return .high
            case .limited: return .limited
            case .lower: return .lower
            case .unknown: return rollback == .protected ? .protectedUnknown : .unknown
            }
        }
        groups = Tier.allCases.compactMap { tier in
            guard let items = grouped[tier] else { return nil }
            return Group(tier: tier, items: items, commands: Self.commands(for: Set(items.map(\.key))))
        }
    }

    package static func commands(for keys: Set<String>) -> [UpdateCommand] {
        let eligible = ServiceVendorUpdatePolicy.eligibleKeys(DockerDesktopUpdatePolicy.eligibleKeys(keys))
        return UpdatePlanner.commands(for: UpdatePlanner.plan(selectedKeys: eligible))
    }

    package enum Origin {
        case bundleAndCask, homebrew, npm, appStore
    }

    package static func origin(of item: OutdatedItem) -> Origin {
        switch item.kind {
        case .cask where item.key.hasPrefix("m:"): .bundleAndCask
        case .cask, .formula: .homebrew
        case .npm: .npm
        case .appStore: .appStore
        }
    }
}
