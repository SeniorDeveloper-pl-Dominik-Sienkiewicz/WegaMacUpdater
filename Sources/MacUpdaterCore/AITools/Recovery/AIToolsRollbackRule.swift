/// Whether a change of one kind of source can be taken back. Only a source whose content comes back
/// together with its record, and whose restore can be verified, gets a private copy and a promise.
public struct AIToolsRollbackRule: Equatable, Sendable {
    /// Whether the source's own tool installs a version older than the installed one. By itself this is
    /// no way back: what the item needs, or its record, may come out different.
    public let installsOlderVersion: Bool
    public let restoresContentWithRecord: Bool
    public let verifiesRestore: Bool

    public var allowsUndo: Bool { restoresContentWithRecord && verifiesRestore }

    /// Claude Code keeps the content, the cache and the record of a plugin by itself.
    public static let plugin = AIToolsRollbackRule(
        installsOlderVersion: false, restoresContentWithRecord: false, verifiesRestore: false
    )

    private init(installsOlderVersion: Bool, restoresContentWithRecord: Bool, verifiesRestore: Bool) {
        self.installsOlderVersion = installsOlderVersion
        self.restoresContentWithRecord = restoresContentWithRecord
        self.verifiesRestore = verifiesRestore
    }

    public init(for method: AIToolsChangeMethod) {
        self = switch method {
        case .skillsCLI:
            Self(installsOlderVersion: false, restoresContentWithRecord: true, verifiesRestore: true)
        case .git:
            // An older commit can be checked out, but the user's branch would have to move back.
            Self(installsOlderVersion: true, restoresContentWithRecord: false, verifiesRestore: true)
        case .uv:
            // An older version is resolved anew, so its dependencies may differ from the ones before.
            Self(installsOlderVersion: true, restoresContentWithRecord: false, verifiesRestore: false)
        case .ollama:
            // A model's name always gives the newest build.
            Self(installsOlderVersion: false, restoresContentWithRecord: false, verifiesRestore: true)
        case .geminiCLI:
            Self(installsOlderVersion: false, restoresContentWithRecord: false, verifiesRestore: false)
        case .restore:
            // What an undo replaces is not copied, so an undo is final.
            Self(installsOlderVersion: false, restoresContentWithRecord: false, verifiesRestore: true)
        }
    }
}
