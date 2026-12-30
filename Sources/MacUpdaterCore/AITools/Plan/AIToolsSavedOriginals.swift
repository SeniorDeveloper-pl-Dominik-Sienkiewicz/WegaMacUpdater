import CryptoKit
import Foundation

/// What the installed revision of each plugin holds as its author shipped it, saved before a catalog
/// refresh takes that revision away. The file lies beside the operation journal and holds relative
/// paths and hashes, never an address or a path of this Mac.
///
/// Only a cloned catalog is covered. A catalog copy without Git holds no revision that could be read,
/// and a plugin in a repository of its own is not in the catalog at all; both stay unknown.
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

    /// Version 1 told converted files by the rules of the checkout, not of the revision.
    static let schemaVersion = 2
    static let fileName = "ai-tools-originals.json"
    /// As many files of one plugin as `AIToolsSkillLocalChanges.snapshot` reads for the comparison.
    static let fileCountLimit = 5000
    private static let sizeLimit = 8 * 1024 * 1024
    /// Room for what surrounds the records.
    private static let frameSize = 1024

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
        guard let record = (try? decoded())?.first(where: { $0.key == key }), record.isWhole else { return nil }
        return record.files
    }

    /// Throws only when the file is there and cannot be read now, which says nothing about what it holds.
    func records() throws -> [Record] {
        try decoded().filter(\.isWhole)
    }

    private func decoded() throws -> [Record] {
        guard let data = try storage.readHistoryData(), data.count <= Self.sizeLimit,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.schemaVersion == Self.schemaVersion else { return [] }
        return envelope.records
    }

    /// Replaces what was saved. The first records have the first claim to the room; one that does not
    /// fit is left out whole.
    func save(_ records: [Record]) throws {
        let encoder = JSONEncoder()
        var room = Self.sizeLimit - Self.frameSize
        let fitting = try records.filter { record in
            let size = try encoder.encode(record).count + 1
            guard size <= room else { return false }
            room -= size
            return true
        }
        try storage.write(encoder.encode(Envelope(schemaVersion: Self.schemaVersion, records: fitting)))
    }
}
