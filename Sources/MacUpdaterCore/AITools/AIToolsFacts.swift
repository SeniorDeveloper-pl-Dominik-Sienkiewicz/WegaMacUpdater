import Foundation

/// A text of another program's file that is shown and saved must not carry a path of this Mac.
public enum AIToolsPathText {
    /// Whether `text` begins with `/`, `~` or `file:` in any letter case.
    public static func isPath(_ text: String) -> Bool {
        CleanupPathText.isAbsolute(text)
            || text.unicodeScalars.first == "~"
            || String(text.unicodeScalars.prefix(5)).lowercased() == "file:"
    }

    /// The first `@` of `text` that a path follows.
    static func atBeforePath(in text: String) -> String.Index? {
        text.indices.first { text[$0] == "@" && isPath(String(text[text.index(after: $0)...])) }
    }
}

/// One thing an install or a catalog states about a plugin. A revision has no order.
public enum AIToolsFact: Equatable, Sendable, Codable {
    case version(String)
    case revision(String)

    /// What `text` states, or `nil` when it states nothing: no text, empty text, `unknown` or a path.
    public static func reading(_ text: String?) -> AIToolsFact? {
        guard let text, !text.isEmpty, text != "unknown", !AIToolsPathText.isPath(text) else { return nil }
        return AIToolsRevision.hasForm(text) ? .revision(text) : .version(text)
    }
}

public enum AIToolsRevision {
    /// Whether `text` is 12 or 40 hexadecimal characters, also when all of them are digits.
    public static func hasForm(_ text: String) -> Bool {
        (text.count == 12 || text.count == 40) && text.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    /// Whether two revisions are the same one, in any letter case: equal, or 12 characters that start
    /// the other's 40.
    public static func same(_ a: String, _ b: String) -> Bool {
        let (a, b) = (a.lowercased(), b.lowercased())
        if a == b { return true }
        let (short, long) = a.count < b.count ? (a, b) : (b, a)
        return short.count == 12 && long.count == 40 && long.hasPrefix(short)
    }
}

/// The version and the revision an install states, each when it has one.
public struct AIToolsInstalledFacts: Equatable, Sendable {
    public let version: String?
    public let revision: String?

    public init(version: String?, gitCommitSha: String?) {
        let recorded = gitCommitSha.flatMap { AIToolsRevision.hasForm($0) ? $0 : nil }
        switch AIToolsFact.reading(version) {
        case .version(let text):
            self.version = text
            revision = recorded
        case .revision(let text):
            self.version = nil
            revision = text
        case nil:
            self.version = nil
            revision = recorded
        }
    }
}

public enum AIToolsCatalogName {
    /// Whether `name` may be passed to a command: ASCII letters, digits, `-`, `_` and `.`,
    /// beginning with a letter or a digit.
    public static func isAccepted(_ name: String) -> Bool {
        func isPlain(_ character: Character) -> Bool {
            character.isASCII && (character.isLetter || character.isNumber)
        }
        guard let first = name.first, isPlain(first) else { return false }
        return name.allSatisfy { isPlain($0) || "-_.".contains($0) }
    }
}
