#if DEBUG
import Foundation
import MacUpdaterCore

enum UpdatePreviewScenario: String, CaseIterable {
    case empty, firstScan, refreshing, incomplete, hidden, eightResults, fiveHundredResults
    case failure, interrupted, rolledBack, publisherChanged

    var fixture: UpdatePreviewFixture {
        let showsRows = self != .empty && self != .firstScan && self != .incomplete && self != .hidden
        let candidates = showsRows ? Self.demoPackages + (self == .fiveHundredResults ? Self.extraPackages : []) : []
        let completed = Set(report?.entries.filter { $0.result == .updated }.map(\.key) ?? [])
        let packages = candidates.filter { !completed.contains($0.key) }
        let manual = showsRows ? Self.demoManual : []
        return UpdatePreviewFixture(scenario: self, packages: packages, manual: manual, report: report)
    }

    private static let demoPackages: [OutdatedItem] = [
        .init(key: "c:firefox", name: "Firefox", from: "132.0", to: "133.0", kind: .cask),
        .init(key: "f:git", name: "git", from: "2.50", to: "2.51", kind: .formula),
        .init(key: "a:1234", name: "Example Notes", from: "1.1", to: "1.2", kind: .appStore),
        .init(key: "n:typescript", name: "typescript", from: "5.7", to: "5.8", kind: .npm)
    ]

    private static var extraPackages: [OutdatedItem] {
        (1...492).map { index in
            .init(key: "f:example-\(index)", name: "example-\(index)", from: "1.0", to: "2.0", kind: .formula)
        }
    }

    private static let demoManual: [ManualOutdatedApp] = [
        .init(name: "Example Editor", path: URL(fileURLWithPath: "/Preview/A/Editor.app"),
              installedVersion: "1.0", availableVersion: "2.0", source: .sparkle),
        .init(name: "Example Editor", path: URL(fileURLWithPath: "/Preview/B/Editor.app"),
              installedVersion: "1.1", availableVersion: "2.0", source: .sparkle),
        .init(name: "Example Design", path: URL(fileURLWithPath: "/Preview/Design.app"),
              installedVersion: "3.0", availableVersion: "4.0", source: .cask(token: "example-design")),
        .init(name: "Example Mail", path: URL(fileURLWithPath: "/Preview/Mail.app"),
              installedVersion: "2.1", availableVersion: "2.2", source: .sparkle, origin: .brew)
    ]

    private var report: UpdateRunReport? {
        let verdict: ItemUpdateVerdict?
        switch self {
        case .failure: verdict = .executionFailed
        case .interrupted: verdict = nil
        case .rolledBack: verdict = .rolledBack
        case .publisherChanged: verdict = .publisherChanged(old: "PREVIEWOLD", new: "PREVIEWNEW")
        default: return nil
        }
        let planned = Array(Self.demoPackages.prefix(2))
        let items = planned.enumerated().compactMap { index, item -> ItemUpdateOutcome? in
            guard let result = index == 0 ? verdict : .succeeded else { return nil }
            return .init(key: item.key, name: item.name, kind: item.kind, verdict: result)
        }
        return UpdateRunReport.make(
            planned: planned,
            summary: .init(items: items, diagnostics: [], needsSudoPassword: false),
            skippedKeys: self == .interrupted ? [planned[0].key] : [],
            wasStopped: self == .interrupted,
            startedAt: UpdatePreviewFixture.checkedAt.addingTimeInterval(-120),
            finishedAt: UpdatePreviewFixture.checkedAt, stillOutdatedKeys: [], confirmed: true
        )
    }
}

struct UpdatePreviewFixture: Equatable {
    static let checkedAt = Date(timeIntervalSince1970: 1_797_595_200)
    let scenario: UpdatePreviewScenario
    let packages: [OutdatedItem]
    let manual: [ManualOutdatedApp]
    let report: UpdateRunReport?
    // No HTTP size probe is performed for the synthetic Firefox download.
    let downloadSize: DownloadSizeProbeResult = .unknown

    var hiddenCount: Int { scenario == .hidden ? 8 : 0 }
    var isChecking: Bool { scenario == .firstScan || scenario == .refreshing }
    var incomplete: Bool { scenario == .incomplete }
    var lastCheck: Date? { scenario == .firstScan ? nil : Self.checkedAt }

    var entries: [MenuBarOutdatedEntry] {
        packages.prefix(4).map(Self.entry) + manual.map {
            .init(key: "m:\($0.path.path)", name: $0.name, from: $0.installedVersion,
                  to: $0.availableVersion, possibleSecurityFix: false)
        } + packages.dropFirst(4).map(Self.entry)
    }

    private static func entry(_ item: OutdatedItem) -> MenuBarOutdatedEntry {
        .init(key: item.key, name: item.name, from: item.from, to: item.to, possibleSecurityFix: false)
    }

    var selected: Set<String> { Set(packages.prefix(2).map(\.key)) }

    var band: UpdateBandPresentation {
        .init(totalCount: entries.count, urgentCount: 0, queueCount: selected.count,
              protectionText: selected.isEmpty ? nil : trf("Cofnięcie: %@ z %@", "1", "2"),
              lastCheck: lastCheck, freshness: .fresh,
              sources: ["brew", "mas", "npm", "producenci"].map {
                  .init(token: $0, isVerified: !isChecking && !(incomplete && $0 == "npm"))
              }, wegaLine: selected.isEmpty ? "" : tr("Hau! Nowe paczki?"),
              incompleteNote: incomplete ? tr("skan niepełny") : nil,
              handOffCount: manual.count, nothingToUpdate: entries.isEmpty)
    }

    var scan: UpdateBandScanPresentation? {
        guard isChecking else { return nil }
        // No running wall clock: a missing start time displays a constant elapsed 0:00.
        return .init(progress: .running(scenario == .firstScan ? .brew : .npm),
                     catalogRefreshing: false, startedAt: nil, manual: nil, foundSoFar: entries.count)
    }

    var panel: MenuBarStatusPresentation {
        .init(count: entries.count, isChecking: isChecking, failed: incomplete,
              incomplete: incomplete, lastCheck: lastCheck)
    }

    var summary: UpdateBandSummaryPresentation? {
        report.map { .init(report: $0, scanComplete: !incomplete, handOffCount: manual.count, undoExpiry: nil) }
    }
}
#endif
