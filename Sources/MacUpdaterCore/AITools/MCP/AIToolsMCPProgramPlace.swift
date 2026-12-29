/// Where the program of a server is to be looked for.
///
/// It can hold a path that names the user or a private project, so the path stays inside Core: no
/// description, reflection or dump of this value, or of one that holds it, shows it.
public struct AIToolsMCPProgramPlace: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case path(String)
        /// The client looks for it in `PATH`.
        case searched(name: String)
        /// The configuration alone does not tell, as with a relative path or a `PATH` of its own.
        case notEstablished
    }

    let kind: Kind

    /// `command` is one plain path or name, as `MCPConfigEntry` checks it.
    init(command: String, hasOwnSearchPath: Bool) {
        kind = if command.contains("$") {
            .notEstablished
        } else if CleanupPathText.isAbsolute(command) {
            .path(command)
        } else if command.unicodeScalars.contains("/") || command.unicodeScalars.first == "~" || hasOwnSearchPath {
            .notEstablished
        } else {
            .searched(name: command)
        }
    }
}

extension AIToolsMCPProgramPlace: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "AIToolsMCPProgramPlace" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
