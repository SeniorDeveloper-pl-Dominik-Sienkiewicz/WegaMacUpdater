import CryptoKit
import Darwin
import Foundation

/// The lock file of the Skills CLI with one entry singled out. The entry is taken and replaced as the
/// bytes it is made of, so everything else in the file stays exactly as another program wrote it.
struct AIToolsRecoveryLock: Equatable {
    /// One entry in the bytes of the file. It can hold an address, so it is never shown or logged.
    struct Entry: Codable, Equatable, Sendable {
        let raw: Data

        /// The same for two entries that differ only in spacing or in the order of their fields.
        var fingerprint: String? {
            (try? JSONSerialization.jsonObject(with: raw)).flatMap(AIToolsRecoveryLock.fingerprint)
        }

        /// The hash of the folder as the Skills CLI recorded it, when the entry is the one of a skill
        /// kept in a folder of this name.
        func revision(key: String, folder: String) -> String? {
            guard let fields = try? JSONSerialization.jsonObject(with: raw),
                  let data = try? JSONSerialization.data(withJSONObject: [
                      "version": SkillLock.Kind.shared.rawValue, "skills": [key: fields],
                  ] as [String: Any]),
                  let found = SkillLock(data, kind: .shared)?.entries(forFolder: folder), found.count == 1
            else { return nil }
            return AIToolsChangeState(revision: found[0].folderHash).revision
        }
    }

    let data: Data
    /// `nil` when the file has no entry for the key.
    let entry: Entry?
    /// Covers everything in the file but the entry.
    let restFingerprint: String
    private let range: Range<Int>?
    private let key: String
    /// Right after the opening brace of the entries.
    private let start: Int
    private let isWithoutEntries: Bool

    /// `nil` when the file is not in a form or of a version known here.
    init?(_ data: Data, key: String) {
        let data = Data(data)
        guard SkillLock(data, kind: .shared) != nil || SkillLock(data, kind: .project) != nil,
              var file = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var skills = file["skills"] as? [String: Any] else { return nil }

        var scanner = Scanner(bytes: [UInt8](data))
        guard let fields = scanner.members(at: 0),
              let list = Self.only("skills", in: fields),
              let entries = scanner.members(at: list.lowerBound) else { return nil }
        let range = Self.only(key, in: entries)
        guard (range == nil) == (skills[key] == nil) else { return nil }

        skills[key] = nil
        file["skills"] = skills
        guard let rest = Self.fingerprint(of: file) else { return nil }
        self.data = data
        self.range = range
        self.key = key
        start = list.lowerBound + 1
        isWithoutEntries = entries.isEmpty
        entry = range.map { Entry(raw: data.subdata(in: $0)) }
        restFingerprint = rest
    }

    /// The file with this entry in the place of the present one, or as the first when there is none.
    func settingEntry(_ entry: Entry) -> Data? {
        var result = data
        if let range {
            result.replaceSubrange(range, with: entry.raw)
        } else {
            guard let name = try? JSONEncoder().encode(key) else { return nil }
            result.insert(contentsOf: name + Data(":".utf8) + entry.raw + Data((isWithoutEntries ? "" : ",").utf8), at: start)
        }
        return result
    }

    /// Whether the entry is this one, or is missing for `nil`.
    func holds(_ other: Entry?) -> Bool {
        guard let entry, let other else { return entry == nil && other == nil }
        guard let fingerprint = entry.fingerprint else { return false }
        return fingerprint == other.fingerprint
    }

    /// Reads a lock that is a plain file at its own place. A link there is refused: the file it leads
    /// to could not be replaced without touching the user's own arrangement.
    static func read(_ path: String, key: String) throws(AIToolsChangeBlock) -> AIToolsRecoveryLock {
        guard let data = contents(of: path), let lock = AIToolsRecoveryLock(data, key: key) else {
            throw .recordUnreadable
        }
        return lock
    }

    static func contents(of path: String) -> Data? {
        let url = URL(filePath: path, directoryHint: .notDirectory)
        let parent = url.deletingLastPathComponent().path
        let files = ClaudeProfileFiles(root: URL(filePath: parent, directoryHint: .isDirectory))
        guard let status = try? AIToolsRecoveryTree.status(of: path), status.st_mode & S_IFMT == S_IFREG,
              let folder = try? files.folder(at: parent) else { return nil }
        return try? files.read(url.lastPathComponent, in: folder)
    }

    private static func fingerprint(of object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys) else { return nil }
        return AIToolsRecoveryTree.hex(SHA256.hash(data: data))
    }

    /// `nil` also for a key that is there twice, which names nothing for sure.
    private static func only(_ key: String, in members: [Scanner.Member]) -> Range<Int>? {
        let found = members.filter { $0.key == key }
        return found.count == 1 ? found[0].value : nil
    }

    /// Finds the members of an object in bytes already known to be valid JSON.
    private struct Scanner {
        struct Member {
            let key: String
            let value: Range<Int>
        }

        let bytes: [UInt8]
        private var position = 0

        init(bytes: [UInt8]) {
            self.bytes = bytes
        }

        mutating func members(at start: Int) -> [Member]? {
            position = start
            guard take("{") else { return nil }
            if take("}") { return [] }
            var members: [Member] = []
            repeat {
                guard let key = value(), let name = try? JSONDecoder().decode(String.self, from: Data(bytes[key])),
                      take(":"), let value = value() else { return nil }
                members.append(Member(key: name, value: value))
            } while take(",")
            return take("}") ? members : nil
        }

        private mutating func take(_ character: Unicode.Scalar) -> Bool {
            skipSpace()
            guard position < bytes.count, bytes[position] == UInt8(ascii: character) else { return false }
            position += 1
            return true
        }

        private mutating func skipSpace() {
            while position < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[position]) { position += 1 }
        }

        private mutating func value() -> Range<Int>? {
            skipSpace()
            let start = position
            var depth = 0
            while position < bytes.count {
                switch bytes[position] {
                case UInt8(ascii: "\""):
                    guard skipString() else { return nil }
                    if depth == 0 { return start ..< position }
                    continue
                case UInt8(ascii: "{"), UInt8(ascii: "["):
                    depth += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"):
                    if depth == 0 { return start < position ? start ..< position : nil }
                    depth -= 1
                    if depth == 0 {
                        position += 1
                        return start ..< position
                    }
                case UInt8(ascii: ","), 0x20, 0x09, 0x0A, 0x0D:
                    if depth == 0 { return start < position ? start ..< position : nil }
                default:
                    break
                }
                position += 1
            }
            return nil
        }

        private mutating func skipString() -> Bool {
            position += 1
            while position < bytes.count {
                switch bytes[position] {
                case UInt8(ascii: "\\"): position += 2
                case UInt8(ascii: "\""):
                    position += 1
                    return true
                default: position += 1
                }
            }
            return false
        }
    }
}
