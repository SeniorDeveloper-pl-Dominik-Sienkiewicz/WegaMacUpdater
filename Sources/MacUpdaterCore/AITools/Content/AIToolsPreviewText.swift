/// The words behind an update: what its author says about it and what the changed files say. It is
/// kept in memory while the preview is open and never enters a plan, a log or the history.
public struct AIToolsPreviewText: Equatable, Sendable {
    public let release: AIToolsReleaseText
    public let files: [AIToolsFileText]
    /// `false` when a changed file is missing from `files`.
    public let isComplete: Bool

    public init(release: AIToolsReleaseText, files: [AIToolsFileText], isComplete: Bool) {
        self.release = release
        self.files = files
        self.isComplete = isComplete
    }
}

public enum AIToolsReleaseText: Equatable, Sendable {
    /// The author's own words as plain text; `isCut` when the end was left out, `gaps` what else is missing.
    case described(String, isCut: Bool, gaps: Set<AIToolsReleaseGap> = [])
    /// No release between the installed version and the new one was found. The author may still have
    /// described it in a way that could not be told for certain.
    case notDescribed
    case unreadable
}

public enum AIToolsReleaseGap: Sendable {
    /// The new version itself has no description; only earlier releases have one.
    case offeredVersion
    /// The file has more text near these releases, but not whose it is.
    case unclearText
}

/// How one text file differs.
public struct AIToolsFileText: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        /// `isCut` when the size limit left lines out.
        case lines([AIToolsTextLine], isCut: Bool)
        /// Not text, or not readable as UTF-8.
        case notText
        case tooLarge
        /// Left out on purpose: the file is of a kind that can hold keys or passwords.
        case withheld
    }

    /// A path relative to the compared folder, as in ``AIToolsContentChange/name``.
    public let name: String
    public let kind: AIToolsContentChange.Kind
    public let content: Content
    /// The two sides were not compared to the end, so lines that both have can stand in `content` as
    /// removed and added.
    public let mayShowKeptLines: Bool

    public init(name: String, kind: AIToolsContentChange.Kind, content: Content, mayShowKeptLines: Bool = false) {
        self.name = name
        self.kind = kind
        self.content = content
        self.mayShowKeptLines = mayShowKeptLines
    }
}

public struct AIToolsTextLine: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case same, added, removed
        /// Unchanged lines left out here.
        case gap
    }

    /// What `text` says beside the characters of the file.
    public enum Mark: Equatable, Sendable {
        /// `text` ends with `␍`, because the line ends with a carriage return and others do not.
        case carriageReturn
        /// `text` ends with `⊘`, because no newline follows the last line on this side only.
        case missingNewline
        /// Something with the shape of a known key is replaced in `text`.
        case masked
        /// The line is too long, and `…` stands where a part of it is left out.
        case cut
    }

    public let kind: Kind
    /// Hidden characters of the file stay in it as they are: who shows it makes them visible.
    public let text: String
    public let marks: Set<Mark>

    public init(_ kind: Kind, _ text: String, marks: Set<Mark> = []) {
        self.kind = kind
        self.text = text
        self.marks = marks
    }
}
