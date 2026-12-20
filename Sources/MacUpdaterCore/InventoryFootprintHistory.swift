import Foundation

public struct InventoryFootprintChange: Equatable, Sendable {
    public let bundleBytes: Int64?
    public let cacheBytes: Int64?
    public let dataBytes: Int64?
    public let totalBytes: Int64?

    package enum LargestGrowth: Equatable, Sendable {
        package enum Component: Equatable, Sendable {
            case bundle, cache, data
        }

        case unavailable
        case noGrowth
        case growth(components: [Component], bytes: Int64)
    }

    package var largestGrowth: LargestGrowth {
        guard totalBytes != nil else { return .unavailable }
        let components: [(component: LargestGrowth.Component, bytes: Int64?)] = [
            (.bundle, bundleBytes), (.cache, cacheBytes), (.data, dataBytes)
        ]
        guard let largest = components.compactMap({ $0.bytes }).max(), largest > 0 else { return .noGrowth }
        return .growth(components: components.filter { $0.bytes == largest }.map { $0.component }, bytes: largest)
    }

    fileprivate init(from previous: InventoryFootprint, to current: InventoryFootprint) {
        func difference(_ before: Int64?, _ after: Int64?) -> Int64? {
            guard let before, let after, before >= 0, after >= 0 else { return nil }
            return after - before
        }
        bundleBytes = difference(previous.bundleBytes, current.bundleBytes)
        let libraryComparable = previous.includesLibrary && current.includesLibrary
        cacheBytes = libraryComparable ? difference(previous.cacheBytes, current.cacheBytes) : nil
        dataBytes = libraryComparable ? difference(previous.dataBytes, current.dataBytes) : nil
        totalBytes = previous.includesLibrary == current.includesLibrary ? difference(previous.totalBytes, current.totalBytes) : nil
    }
}

public struct InventoryFootprintMeasurement: Sendable {
    public let readAt: Date
    public let previousDate: Date?
    public let sizes: [InstallationIdentity: InventoryFootprint]
    public let changes: [InstallationIdentity: InventoryFootprintChange]
    public let saved: Bool
    package struct Sample: Codable, Sendable {
        package let date: Date
        package let bytes: Int64
    }
    package struct Upgrade: Sendable {
        package let previous: String
        package let current: String
        package let before: Int64
        package let after: Int64
        package var delta: Int64 { after - before }
    }
    package var upgrades: [InstallationIdentity: Upgrade] = [:]
    package var history: [InstallationIdentity: [Sample]] = [:]
}

/// Retains up to twelve comparable local samples per installation. Revisiting a read reuses its
/// comparison, so opening the size column twice cannot replace a useful delta with zero.
public actor InventoryFootprintHistory {
    public static let shared = InventoryFootprintHistory(fileURL: FileScanSnapshotIO.defaultFileURL
        .deletingLastPathComponent().appending(component: "inventory-footprints.json"))

    private struct Entry: Codable {
        let bundleID: String?
        let version: String?
        let size: InventoryFootprint
        let history: [InventoryFootprintMeasurement.Sample]?
    }

    private struct Snapshot: Codable {
        let measuredAt: Date
        let entries: [String: Entry]
    }

    private let file: FileScanSnapshotIO
    private var lastSnapshot: Snapshot?
    private var lastReport: InventoryFootprintMeasurement?

    public init(fileURL: URL) { file = FileScanSnapshotIO(fileURL: fileURL) }

    public func record(_ sizes: [InstallationIdentity: InventoryFootprint], apps: [ApplicationInfo], readAt: Date,
                       measuredAt: Date = .now) throws -> InventoryFootprintMeasurement {
        try Task.checkCancellation()
        if let lastReport, lastReport.readAt == readAt { return lastReport }

        let previous = lastSnapshot ?? load()
        var upgrades = [InstallationIdentity: InventoryFootprintMeasurement.Upgrade]()
        var changes: [InstallationIdentity: InventoryFootprintChange] = [:]
        var entries: [String: Entry] = [:]
        for app in apps {
            let key = app.installation
            guard let size = sizes[key] else { continue }
            let identifier = app.bundleIdentifier?.lowercased()
            let samples = Self.samples(for: identifier, size: size, date: measuredAt,
                                       old: previous?.entries[key.rawValue], oldDate: previous?.measuredAt)
            let version = app.version.flatMap(Self.numericVersion)
            entries[key.rawValue] = Entry(bundleID: identifier, version: version, size: size, history: samples)
            if let identifier, !identifier.isEmpty, let old = previous?.entries[key.rawValue], identifier == old.bundleID {
                changes[key] = InventoryFootprintChange(from: old.size, to: size)
                if let previousDate = previous?.measuredAt, previousDate < measuredAt,
                   let from = old.version.flatMap(Self.numericVersion), let version,
                   compareVersions(from, version, scheme: .numericBuild) == .orderedAscending,
                   let before = old.size.bundleBytes, let after = size.bundleBytes, before >= 0, after >= 0 {
                    upgrades[key] = .init(previous: from, current: version, before: before, after: after)
                }
            }
        }
        let snapshot = Snapshot(measuredAt: measuredAt, entries: entries)
        try Task.checkCancellation()
        var saved = true
        do { try file.write(JSONEncoder().encode(snapshot)) } catch { saved = false }
        lastSnapshot = snapshot
        var report = InventoryFootprintMeasurement(readAt: readAt, previousDate: previous?.measuredAt,
                                                   sizes: sizes, changes: changes, saved: saved)
        report.upgrades = upgrades
        for key in sizes.keys { report.history[key] = entries[key.rawValue]?.history }
        lastReport = report
        return report
    }

    private static func numericVersion(_ value: String) -> String? {
        guard value.utf8.count <= 96, value.wholeMatch(of: /[0-9]+(?:\.[0-9]+)*/) != nil else { return nil }
        return value
    }

    private static func samples(for id: String?, size: InventoryFootprint, date: Date,
                                old: Entry?, oldDate: Date?) -> [InventoryFootprintMeasurement.Sample] {
        guard let id, !id.isEmpty else { return [] }
        var result: [InventoryFootprintMeasurement.Sample] = []
        if let old, old.bundleID == id, old.size.includesLibrary == size.includesLibrary, let oldDate {
            if let history = old.history {
                result = history.filter { $0.bytes >= 0 && $0.date < date && $0.date <= oldDate }
            } else if let bytes = old.size.totalBytes, oldDate < date {
                result = [.init(date: oldDate, bytes: bytes)]
            }
        }
        if let bytes = size.totalBytes { result.append(.init(date: date, bytes: bytes)) }
        return Array(result.suffix(12))
    }

    private func load() -> Snapshot? {
        guard let data = try? file.read() else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }
}
