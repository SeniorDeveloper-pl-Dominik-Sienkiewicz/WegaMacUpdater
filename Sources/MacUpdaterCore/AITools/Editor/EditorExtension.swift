/// One extension that an editor's own list names, in one local profile.
public struct EditorExtension: Equatable, Sendable {
    public let publisher: String
    public let name: String
    public let version: String
    public let editor: AIToolsAgent
    /// The editor's own identifier of the profile, `nil` for its default one.
    public let profile: String?
    /// Why Wega may not change this install itself; `nil` when nothing stands in the way.
    public let changeBlock: EditorExtensionChangeBlock?

    public var id: String { "\(publisher).\(name)" }

    public var item: AIToolsItem { .editorExtension(id: id, editor: editor, profile: profile) }

    /// No local file states a newest version, so nothing is ever newer than what is installed.
    public var comparison: AIToolsComparison { .noData(.catalogStatesNothing) }
}

public enum EditorExtensionChangeBlock: Equatable, Sendable {
    /// The app that answers for this editor on this Mac was not confirmed to be that product.
    case productUnconfirmed
    /// The profile cannot be named to the editor: it has no name of its own that a command takes.
    case noSelectableProfile
}

/// A profile beside the default one.
public struct EditorExtensionProfile: Equatable, Sendable {
    public let id: String
    public let name: String?
    public let list: EditorExtensionProfileList
}

public enum EditorExtensionProfileList: Equatable, Sendable {
    case own
    /// The profile uses the default profile's extensions, so it has no entries of its own.
    case sharesDefault
    case unreadable(AIToolsCheckFailure)
}

/// What one editor keeps on this Mac. Extensions of remote hosts are never part of it.
public struct EditorExtensionList: Equatable, Sendable {
    public let extensions: [EditorExtension]
    public let profiles: [EditorExtensionProfile]
    /// `false` when the profiles are not known; the default profile's extensions still are.
    public let areProfilesReadable: Bool
    public let unreadableEntryCount: Int
    /// Whether the editor has opened a remote window, whose extensions live on the other side.
    public let hasRemoteWindows: Bool
}

public enum EditorExtensionOutcome: Equatable, Sendable {
    case read(EditorExtensionList)
    case notFound
    case failed(AIToolsCheckFailure)
}

public struct EditorExtensionReport: Equatable, Sendable {
    public let editor: AIToolsAgent
    public let outcome: EditorExtensionOutcome
}
