import Foundation

/// Keeps the last Claude Code plugin check in a file of its own, beside `last-scan.json`.
///
/// The app scan's file, its `ScanSnapshot` and that schema are not touched. A missing, damaged
/// or other-version file reads as no result, without a message.
public struct AIToolsSavedResult: AIToolsResultStoring {
    /// The only schema this build writes and reads. Another version is ignored, not migrated.
    public static let schemaVersion = 1
    public static let fileName = "ai-tools-last-check.json"

    private let io: any ScanSnapshotIO

    public init(io: any ScanSnapshotIO) {
        self.io = io
    }

    public static func live() -> AIToolsSavedResult {
        AIToolsSavedResult(io: FileScanSnapshotIO(fileURL: fileURL(beside: FileScanSnapshotIO.defaultFileURL)))
    }

    public static func fileURL(beside scanFile: URL) -> URL {
        scanFile.deletingLastPathComponent().appendingPathComponent(fileName)
    }

    public func load() -> AIToolsCheckResult? {
        guard let data = try? io.read(),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.schemaVersion == Self.schemaVersion
        else { return nil }
        return envelope.result
    }

    public func save(_ result: AIToolsCheckResult?) {
        guard let data = try? JSONEncoder().encode(Envelope(schemaVersion: Self.schemaVersion, result: result)) else {
            return
        }
        try? io.write(data)
    }

    private struct Envelope: Codable {
        let schemaVersion: Int
        let result: AIToolsCheckResult?
    }
}
