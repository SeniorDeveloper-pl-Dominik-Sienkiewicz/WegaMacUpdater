import CryptoKit
import Foundation

/// What the Skills CLI recorded about the skills it installed. Two shapes are known: the lock of the
/// shared folder and the lock of one project.
struct SkillLock {
    enum Kind: Int {
        case project = 2
        case shared = 3
    }

    struct Entry {
        /// Fit to be shown.
        let source: String?
        let folderHash: String?
        let isCopy: Bool
        let sourceType: String?
        let hasSkillPath: Bool
        /// Kept at one branch, tag or commit of its source.
        let isPinned: Bool
        /// Installed under another name than the one its source gives it.
        let isRenamed: Bool
        /// Of everything recorded, and of where the skill comes from alone.
        let fingerprint: String
        let sourceFingerprint: String

        var origin: AIToolsSkillOrigin { .skillsCLI(source: source, folderHash: folderHash) }
    }

    static let empty = SkillLock(entries: [:])

    private let entries: [String: Entry]

    private init(entries: [String: Entry]) {
        self.entries = entries
    }

    /// `nil` when the lock is not in the form known for `kind`.
    init?(_ data: Data, kind: Kind) {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object["version"] as? Int == kind.rawValue,
              let skills = object["skills"] as? [String: [String: Any]] else { return nil }
        entries = skills.mapValues(Self.entry)
    }

    /// The entries whose skill the CLI keeps in a folder of this name; more than one tells nothing.
    func entries(forFolder name: String) -> [Entry] {
        entries.filter { Self.folderName(of: $0.key) == name }.map(\.value)
    }

    func entry(named key: String) -> Entry? {
        entries[key]
    }

    /// The fingerprint of every other entry, by its key.
    func fingerprints(except key: String) -> [String: String] {
        entries.filter { $0.key != key }.mapValues(\.fingerprint)
    }

    private static func entry(_ fields: [String: Any]) -> Entry {
        // A project lock may hash `SKILL.md` alone, which says nothing about the folder.
        let hash = fields["computedHashScope"] as? String == "skill-file"
            ? nil
            : (fields["skillFolderHash"] ?? fields["computedHash"]) as? String
        return Entry(
            source: fields["sourceType"] as? String == "github"
                ? (fields["source"] as? String).flatMap(gitHubAddress)
                : nil,
            folderHash: hash?.isEmpty == false ? hash : nil,
            isCopy: fields["installMode"] as? String == "copy",
            sourceType: fields["sourceType"] as? String,
            hasSkillPath: (fields["skillPath"] as? String)?.isEmpty == false,
            isPinned: fields["ref"] != nil,
            isRenamed: fields["skillName"] != nil,
            fingerprint: fingerprint(fields),
            sourceFingerprint: fingerprint(fields.filter { ["source", "sourceType", "sourceUrl", "skillPath"].contains($0.key) })
        )
    }

    private static func fingerprint(_ fields: [String: Any]) -> String {
        // The fields come from parsed JSON, so they can always be written as JSON again.
        let data = (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Only a plain `owner/repository` is shown: any other source may hold a password, a token or a
    /// path of this Mac.
    private static func gitHubAddress(_ source: String) -> String? {
        let parts = source.split(separator: "/", omittingEmptySubsequences: false)
        let isPlain = parts.count == 2 && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }
        }
        return isPlain ? "github.com/\(source)" : nil
    }

    /// The folder the Skills CLI gives a skill of this name. Its rule for names that are not ASCII is
    /// not known here, so such a name matches only a folder of the same spelling.
    private static func folderName(of key: String) -> String {
        guard key.allSatisfy(\.isASCII) else { return key }
        let replaced = key.lowercased().replacing(/[^a-z0-9._]+/, with: "-")
        return String(replaced.trimmingCharacters(in: CharacterSet(charactersIn: ".-")).prefix(255))
    }
}
