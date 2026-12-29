/// What differs between the installed content and the content an update would bring.
public struct AIToolsContentChanges: Equatable, Sendable {
    public let changes: [AIToolsContentChange]
    /// `false` when any part could not be compared; `changes` then holds only what is known.
    public let isComplete: Bool

    /// Nothing was compared.
    public static let unverified = AIToolsContentChanges(changes: [], isComplete: false)

    public init(changes: [AIToolsContentChange], isComplete: Bool) {
        self.changes = changes
        self.isComplete = isComplete
    }
}

public struct AIToolsContentChange: Hashable, Sendable {
    public enum Part: Hashable, Sendable, CaseIterable {
        case script
        case hook
        case mcpServer
        case tool
        case instruction
        case access
    }

    public enum Kind: Hashable, Sendable, CaseIterable {
        case added
        case changed
        case removed
    }

    public let part: Part
    public let kind: Kind
    /// A path relative to the compared folder, or the name of a hook event, a server or an access.
    public let name: String

    public init(part: Part, kind: Kind, name: String) {
        self.part = part
        self.kind = kind
        self.name = name
    }
}
