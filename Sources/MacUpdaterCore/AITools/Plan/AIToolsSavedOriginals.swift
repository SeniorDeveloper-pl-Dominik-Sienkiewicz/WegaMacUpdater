import CryptoKit
import Foundation

/// What the installed revision of each plugin holds as its author shipped it, saved before a catalog
/// refresh takes that revision away. The file lies beside the operation journal and holds relative
/// paths and hashes, never an address or a path of this Mac.
///
/// Anything missing, damaged, incomplete or of another version reads as nothing known.
public struct AIToolsSavedOriginals: Sendable {
    /// What a record was made for. It serves nothing that differs in any part.
    struct Key: Codable, Hashable {
        let plugin: AIToolsPluginIdentity
        let revision: String
        /// ``AIToolsClaudePlanning/sourceFingerprint(ofCatalog:)``.
        let source: String
    }

    struct File: Codable, Equatable {
        /// As Git writes it, such as `100644`.
        let mode: String
        /// Git's hash of the content.
        let hash: String
        /// Whether Git converts the file, so that it may differ from its commit untouched.
        let isConverted: Bool
    }

    struct Record: Codable {
        let key: Key
        /// By the path from the plugin's folder.
        let files: [String: File]
        private let seal: String

        init(key: Key, files: [String: File]) throws {
            self.key = key
            self.files = files
            seal = try Self.seal(key, files)
        }

        var isWhole: Bool {
            !files.isEmpty && seal == (try? Self.seal(key, files))
                && files.values.allSatisfy { $0.hash.count == 40 && AIToolsRevision.hasForm($0.hash) }
        }

        private static func seal(_ key: Key, _ files: [String: File]) throws -> String {
            struct Content: Encodable {
                let key: Key
                let files: [String: File]
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return AIToolsSavedOriginals.hash(of: try encoder.encode(Content(key: key, files: files)))
        }
    }

    private struct Envelope: Codable {
        let schemaVersion: Int
        let records: [Record]
    }

    private struct TooLarge: Error {}

    static let schemaVersion = 1
    static let fileName = "ai-tools-originals.json"
    static let fileCountLimit = 40_000
    private static let sizeLimit = 16 * 1024 * 1024

    private let storage: any UpdateJournalStorage

    public init(storage: any UpdateJournalStorage) {
        self.storage = storage
    }

    public static func live() -> AIToolsSavedOriginals {
        let folder = AIToolsOperationJournal.defaultFileURL.deletingLastPathComponent()
        return AIToolsSavedOriginals(storage: FileUpdateJournalStorage(fileURL: folder.appendingPathComponent(fileName)))
    }

    static func hash(of data: Data) -> String {
        AIToolsSkillLocalChanges.hex(SHA256.hash(data: data))
    }

    func files(for key: Key) -> [String: File]? {
        records().first { $0.key == key }?.files
    }

    func records() -> [Record] {
        guard let data = try? storage.readHistoryData(), data.count <= Self.sizeLimit,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.schemaVersion == Self.schemaVersion else { return [] }
        return envelope.records.filter(\.isWhole)
    }

    /// Replaces what was saved. Records that no longer fit are left out whole, the last ones first.
    func save(_ records: [Record]) throws {
        var room = Self.fileCountLimit
        let fitting = records.prefix {
            room -= $0.files.count
            return room >= 0
        }
        let data = try JSONEncoder().encode(Envelope(schemaVersion: Self.schemaVersion, records: Array(fitting)))
        guard data.count <= Self.sizeLimit else { throw TooLarge() }
        try storage.write(data)
    }
}
