import CryptoKit
import Foundation

/// What a private copy was made of. It holds paths and stays in the user's own folder of copies.
struct AIToolsRecoveryManifest: Codable, Equatable, Sendable {
    static let fileName = "manifest.json"

    let operation: UUID
    let createdAt: Date
    let folder: String
    let lockFile: String
    let lockKey: String
    /// The owner of the folder and of the lock file.
    let folderOwner: UInt32
    let lockOwner: UInt32
    let tree: AIToolsRecoveryTree
    let entry: AIToolsRecoveryLock.Entry

    var folderName: String { URL(filePath: folder, directoryHint: .notDirectory).lastPathComponent }

    var material: AIToolsRecoveryMaterial {
        AIToolsRecoveryMaterial(folder: folder, lockFile: lockFile, lockKey: lockKey)
    }
}

/// What the change left behind, by which a later edit is seen.
struct AIToolsRecoveryResult: Codable, Equatable, Sendable {
    static let fileName = "result.json"

    /// `nil` when the folder was not there.
    let fingerprint: String?
    /// `nil` when the lock had no entry of the skill.
    let entry: AIToolsRecoveryLock.Entry?
    /// Whether nobody could tell what this is.
    var isUnproven: Bool?
    /// Whether it was no longer what the read after the change had verified.
    var isEdited: Bool?
}

/// A saved value with a digest of its bytes, so that a damaged file is never taken for a whole one.
struct AIToolsRecoverySealed: Codable {
    private static let schemaVersion = 1

    private let schemaVersion: Int
    private let digest: String
    private let content: Data

    static func encode(_ value: some Encodable) throws -> Data {
        let content = try JSONEncoder().encode(value)
        return try JSONEncoder().encode(Self(schemaVersion: schemaVersion, digest: digest(of: content), content: content))
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) -> Value? {
        guard let sealed = try? JSONDecoder().decode(Self.self, from: data),
              sealed.schemaVersion == schemaVersion, sealed.digest == digest(of: sealed.content) else { return nil }
        return try? JSONDecoder().decode(type, from: sealed.content)
    }

    private static func digest(of content: Data) -> String {
        AIToolsRecoveryTree.hex(SHA256.hash(data: content))
    }
}

/// A skill's folder and its entry in the lock, read together.
struct AIToolsRecoveryInstall {
    /// `nil` when there is nothing at the place of the folder.
    let tree: AIToolsRecoveryTree?
    let lock: AIToolsRecoveryLock

    init(_ material: AIToolsRecoveryMaterial, upTo limit: Int64) throws(AIToolsChangeBlock) {
        tree = try AIToolsRecoveryTree.readIfPresent(material.folder, upTo: limit)
        lock = try AIToolsRecoveryLock.read(material.lockFile, key: material.lockKey)
    }

    /// Whether the content and the entry are the given ones; `nil` stands for a missing one. Spacing in
    /// the lock does not count.
    func holds(_ fingerprint: String?, _ entry: AIToolsRecoveryLock.Entry?) -> Bool {
        tree?.fingerprint == fingerprint && lock.holds(entry)
    }
}
