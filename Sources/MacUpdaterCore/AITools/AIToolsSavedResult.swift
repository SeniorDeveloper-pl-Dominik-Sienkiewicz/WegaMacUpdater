import Foundation

/// Keeps the last Claude Code plugin check in a file of its own, beside `last-scan.json`.
///
/// The app scan's file, its `ScanSnapshot` and that schema are not touched. A missing, damaged
/// or other-version file reads as no result, without a message; a failed save is reported once.
public struct AIToolsSavedResult: AIToolsResultStoring {
    /// The only schema this build writes and reads. Another version is ignored, not migrated.
    public static let schemaVersion = 1
    public static let fileName = "ai-tools-last-check.json"

    private let io: any ScanSnapshotIO
    private let report: (String) -> Void

    public init(io: any ScanSnapshotIO, report: @escaping (String) -> Void = { WegaLog.error(.app, $0) }) {
        self.io = io
        self.report = report
    }

    public static func live() -> AIToolsSavedResult {
        AIToolsSavedResult(io: FileScanSnapshotIO(fileURL: fileURL(beside: FileScanSnapshotIO.defaultFileURL)))
    }

    public static func fileURL(beside scanFile: URL) -> URL {
        scanFile.deletingLastPathComponent().appendingPathComponent(fileName)
    }

    /// One log line for a failed save. The kind of error is its domain and code; its text can hold a path.
    public static func failureLine(for error: any Error) -> String {
        let nsError = error as NSError
        return "Zapis ostatniego wyniku Claude Code nie powiódł się: \(nsError.domain), kod \(nsError.code)"
    }

    public func load() -> AIToolsCheckResult? {
        guard let data = try? io.read(),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.schemaVersion == Self.schemaVersion
        else { return nil }
        return envelope.result
    }

    public func save(_ result: AIToolsCheckResult?) {
        do {
            let data = try JSONEncoder().encode(Envelope(schemaVersion: Self.schemaVersion, result: result))
            try io.write(data)
        } catch {
            report(Self.failureLine(for: error))
        }
    }

    private struct Envelope: Codable {
        let schemaVersion: Int
        let result: AIToolsCheckResult?
    }
}
