import CryptoKit
import Darwin
import Foundation

/// Everything in one folder, by path, type, permissions and content. Links are described and never followed.
struct AIToolsRecoveryTree: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case folder, file, link
    }

    struct Entry: Codable, Equatable, Sendable {
        /// Relative to the folder; empty for the folder itself.
        let path: String
        let kind: Kind
        let permissions: UInt16
        /// Of a file's content or of the path a link names; empty for a folder.
        let digest: String
    }

    /// A folder with more entries than this is no skill Wega copies.
    static let entryLimit = 20_000

    /// Sorted by the bytes of the path, so a folder comes before what it holds.
    let entries: [Entry]
    /// The bytes of all files.
    let size: Int64

    /// Covers the path, the type, the executable bit and the content of every entry.
    var fingerprint: String {
        var hash = SHA256()
        for entry in entries {
            let isExecutable = entry.kind == .file && entry.permissions & UInt16(S_IXUSR) != 0
            hash.update(data: Data("\(entry.path)\0\(entry.kind.rawValue)\0\(isExecutable)\0\(entry.digest)\0".utf8))
        }
        return Self.hex(hash.finalize())
    }

    /// A private copy has only its owner's permissions, so the ones of the original come from its manifest.
    func withPermissions(of original: AIToolsRecoveryTree) -> AIToolsRecoveryTree {
        let known = Dictionary(original.entries.map { ($0.path, $0.permissions) }, uniquingKeysWith: { first, _ in first })
        return AIToolsRecoveryTree(entries: entries.map {
            Entry(path: $0.path, kind: $0.kind, permissions: known[$0.path] ?? $0.permissions, digest: $0.digest)
        }, size: size)
    }

    // MARK: - Reading

    /// `folder` is a canonical path. Git's own data and special files are refused, because a copy
    /// without them would be half a copy.
    static func read(_ folder: String, upTo limit: Int64) throws(AIToolsChangeBlock) -> AIToolsRecoveryTree {
        let found = try list(folder, upTo: limit)
        var entries: [Entry] = []
        for (path, status) in found.entries {
            let place = Self.place(path, in: folder)
            let (kind, digest): (Kind, String) = switch status.st_mode & S_IFMT {
            case S_IFDIR: (.folder, "")
            case S_IFLNK: (.link, hex(SHA256.hash(data: try destination(of: place))))
            default: (.file, try contents(of: place, size: status.st_size) { _ in })
            }
            entries.append(Entry(path: path, kind: kind, permissions: UInt16(status.st_mode & 0o777), digest: digest))
        }
        return AIToolsRecoveryTree(entries: entries, size: found.size)
    }

    /// `nil` only when nothing at all is at that place.
    static func readIfPresent(_ folder: String, upTo limit: Int64) throws(AIToolsChangeBlock) -> AIToolsRecoveryTree? {
        do throws(AIToolsChangeBlock) {
            _ = try status(of: folder)
        } catch {
            guard error == .itemMissing else { throw error }
            return nil
        }
        return try read(folder, upTo: limit)
    }

    /// The bytes of all files under `folder`, without reading them.
    static func size(of folder: String) -> Int64? {
        try? list(folder, upTo: .max).size
    }

    private static func list(
        _ folder: String, upTo limit: Int64
    ) throws(AIToolsChangeBlock) -> (entries: [(path: String, status: stat)], size: Int64) {
        let reader = ClaudeProfileFiles(root: URL(filePath: folder, directoryHint: .isDirectory))
        var size: Int64 = 0
        do {
            let root = try reader.folder(at: folder)
            guard root.path == folder else { throw AIToolsChangeBlock.unreadable }
            var entries = [(path: "", status: try status(of: folder))]
            var pending = [""]
            while let directory = pending.popLast() {
                for name in try reader.names(in: directory.isEmpty ? root : reader.folder(directory, in: root)) {
                    guard !Task.isCancelled else { throw AIToolsChangeBlock.unreadable }
                    guard name.lowercased() != ".git" else { throw AIToolsChangeBlock.noBasis(.unsupportedContent) }
                    let path = directory.isEmpty ? name : directory + "/" + name
                    let status = try status(of: place(path, in: folder))
                    switch status.st_mode & S_IFMT {
                    case S_IFDIR: pending.append(path)
                    case S_IFREG: size += status.st_size
                    case S_IFLNK: break
                    default: throw AIToolsChangeBlock.noBasis(.unsupportedContent)
                    }
                    entries.append((path, status))
                    guard size <= limit, entries.count <= entryLimit else { throw AIToolsChangeBlock.copyTooLarge }
                }
            }
            return (entries.sorted { $0.path.utf8.lexicographicallyPrecedes($1.path.utf8) }, size)
        } catch {
            throw error as? AIToolsChangeBlock ?? (error as? ClaudeProfileFiles.Refusal == .missing ? .itemMissing : .unreadable)
        }
    }

    // MARK: - Copying

    enum Permissions {
        case ownerOnly
        case recorded
    }

    /// Writes these entries of `source` into the new folder `target`. What came out has to be read to be known.
    func copy(from source: String, to target: String, _ permissions: Permissions) throws {
        for entry in entries {
            let (from, to) = (Self.place(entry.path, in: source), Self.place(entry.path, in: target))
            switch entry.kind {
            case .folder:
                try Self.check(mkdir(to, 0o700))
            case .link:
                let destination = try Self.destination(of: from) + [0]
                try Self.check(destination.withUnsafeBytes { bytes in
                    bytes.baseAddress.map { symlink($0.assumingMemoryBound(to: CChar.self), to) } ?? -1
                })
            case .file:
                let mode = permissions == .recorded ? mode_t(entry.permissions) : 0o600
                try Self.write(to, mode: mode) { file in
                    _ = try Self.contents(of: from, size: Self.status(of: from).st_size) { try file.write(contentsOf: $0) }
                }
            }
        }
        guard permissions == .recorded else { return }
        for entry in entries.reversed() where entry.kind == .folder {
            // Without these the owner could not take the folder away again.
            try Self.check(chmod(Self.place(entry.path, in: target), mode_t(entry.permissions) | S_IRWXU))
        }
    }

    /// Creates a file that is not there yet and puts it on the disk before it returns.
    static func write(_ path: String, mode: mode_t, _ fill: (FileHandle) throws -> Void) throws {
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW_ANY | O_CLOEXEC, 0o600)
        try check(descriptor)
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try fill(file)
        try check(fchmod(descriptor, mode))
        try check(fsync(descriptor))
    }

    static func check(_ result: Int32) throws {
        guard result >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    static func status(of path: String) throws(AIToolsChangeBlock) -> stat {
        var status = stat()
        guard lstat(path, &status) == 0 else { throw errno == ENOENT || errno == ENOTDIR ? .itemMissing : .unreadable }
        return status
    }

    static func hex(_ digest: some Sequence<UInt8>) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func place(_ path: String, in folder: String) -> String {
        path.isEmpty ? folder : folder + "/" + path
    }

    /// Gives the digest. A file whose length is not `size` changes right now and is refused.
    private static func contents(
        of path: String, size: off_t, _ take: (Data) throws -> Void
    ) throws(AIToolsChangeBlock) -> String {
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC)
        guard descriptor >= 0 else { throw .unreadable }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { throw .unreadable }
        var hash = SHA256()
        var count: off_t = 0
        do {
            while count <= size, let part = try file.read(upToCount: 1 << 20), !part.isEmpty {
                try Task.checkCancellation()
                hash.update(data: part)
                count += off_t(part.count)
                try take(part)
            }
        } catch {
            throw .unreadable
        }
        guard count == size else { throw .unreadable }
        return hex(hash.finalize())
    }

    private static func destination(of link: String) throws(AIToolsChangeBlock) -> Data {
        var buffer = Data(count: Int(PATH_MAX))
        let count = buffer.withUnsafeMutableBytes { bytes in
            bytes.baseAddress.map { readlink(link, $0.assumingMemoryBound(to: CChar.self), bytes.count) } ?? -1
        }
        guard count > 0, count < buffer.count else { throw .unreadable }
        return buffer.prefix(count)
    }
}
