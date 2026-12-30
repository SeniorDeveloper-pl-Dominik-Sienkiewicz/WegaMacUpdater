import Foundation
import CryptoKit

/// The two hashes the Skills CLI records: git's tree hash for a GitHub source, and its own SHA-256 of
/// the folder's content for every other source.
extension AIToolsSkillLocalChanges {
    private static let skippedFolders: Set<String> = [".git", "__pycache__", "__pypackages__"]
    private static let skippedFile = "metadata.json"
    private static let finderFile = ".DS_Store"

    /// Returns only when the folder is the one `record` was made from.
    static func match(folder: String, record: String?) throws(AIToolsSkillNoBasis) {
        guard let record, !record.isEmpty else { throw .noRecord }
        let isHex = record.utf8.allSatisfy { "0123456789abcdef".utf8.contains($0) }
        guard isHex, record.count == 40 || record.count == 64 else { throw .unsupportedRecord }

        let snapshot = try snapshot(of: folder)
        if record.count == 40 {
            try matchTree(snapshot, record)
        } else {
            try matchContent(snapshot, record)
        }
    }

    static func isFinderFile(_ path: String) -> Bool {
        path.split(separator: "/").last.map { $0 == finderFile } ?? false
    }

    static func blobHash(_ content: Data) -> [UInt8] {
        objectHash("blob", content)
    }

    static func hex(_ digest: some Sequence<UInt8>) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    static func withUnixLineEndings(_ content: Data) -> Data {
        guard !content.contains(0) else { return content }
        var result = Data(capacity: content.count)
        for byte in content {
            if byte == UInt8(ascii: "\n"), result.last == UInt8(ascii: "\r") { result.removeLast() }
            result.append(byte)
        }
        return result
    }

    private static func matchTree(_ snapshot: Snapshot, _ record: String) throws(AIToolsSkillNoBasis) {
        let matches = variants(of: snapshot.files).contains { files in
            let nested = files.map { file in
                (ArraySlice(file.path.utf8.split(separator: UInt8(ascii: "/")).map(Array.init)), file)
            }
            return hex(treeHash(nested)) == record
        }
        guard matches else { throw .differsFromRecord }
        guard !snapshot.holdsGitData else { throw .uncoveredFiles }
    }

    private static func matchContent(_ snapshot: Snapshot, _ record: String) throws(AIToolsSkillNoBasis) {
        // The CLI follows some links while hashing and drops others, so a link leaves nothing to compare.
        guard !snapshot.files.contains(where: { $0.mode == .link }) else { throw .unsupportedContent }
        let covered = snapshot.files.filter { file in
            let parts = file.path.split(separator: "/").map(String.init)
            return parts.last != skippedFile && skippedFolders.isDisjoint(with: parts.dropLast())
        }
        if variants(of: covered).contains(where: { contentHash($0) == record }) {
            guard covered.count == snapshot.files.count, !snapshot.holdsGitData else { throw .uncoveredFiles }
            return
        }
        // A project's lock may hash `SKILL.md` alone, and the origin does not say which hash it holds.
        let skillFile = covered.filter { $0.path.lowercased() == "skill.md" }
        throw contentHash(skillFile) == record ? .uncoveredFiles : .differsFromRecord
    }

    /// Finder adds its file to any folder it shows; a source may also have committed one.
    private static func variants(of files: [File]) -> [[File]] {
        [files.filter { !isFinderFile($0.path) }, files]
    }

    private static func contentHash(_ files: [File]) -> String {
        var hash = SHA256()
        for file in files.sorted(by: { $0.path.utf8.lexicographicallyPrecedes($1.path.utf8) }) {
            let content = withUnixLineEndings(file.content)
            hash.update(data: Data("\(file.path)\0\(content.count)\0".utf8))
            hash.update(data: content)
        }
        return hex(hash.finalize())
    }

    private static func objectHash(_ kind: String, _ content: Data) -> [UInt8] {
        var hash = Insecure.SHA1()
        hash.update(data: Data("\(kind) \(content.count)\0".utf8))
        hash.update(data: content)
        return Array(hash.finalize())
    }

    private typealias Nested = (parts: ArraySlice<[UInt8]>, file: File)

    private struct TreeRecord {
        /// Git orders a folder as if its name ended in a slash.
        let order: [UInt8]
        let header: [UInt8]
        let hash: [UInt8]

        init(mode: String, name: [UInt8], order: [UInt8], hash: [UInt8]) {
            self.order = order
            self.header = Array("\(mode) ".utf8) + name + [0]
            self.hash = hash
        }
    }

    private static func treeHash(_ files: [Nested]) -> [UInt8] {
        var records: [TreeRecord] = []
        var folders: [[UInt8]: [Nested]] = [:]
        for (parts, file) in files {
            guard let name = parts.first else { continue }
            if parts.count == 1 {
                records.append(TreeRecord(mode: file.mode.rawValue, name: name, order: name, hash: blobHash(file.content)))
            } else {
                folders[name, default: []].append((parts.dropFirst(), file))
            }
        }
        for (name, inside) in folders {
            let order = name + [UInt8(ascii: "/")]
            records.append(TreeRecord(mode: "40000", name: name, order: order, hash: treeHash(inside)))
        }
        var content = Data()
        for record in records.sorted(by: { $0.order.lexicographicallyPrecedes($1.order) }) {
            content.append(contentsOf: record.header + record.hash)
        }
        return objectHash("tree", content)
    }
}
