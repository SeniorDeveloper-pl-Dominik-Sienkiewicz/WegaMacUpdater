/// One copy of an agent's command on this Mac.
///
/// It holds paths of this Mac, so it is kept in memory only: never saved, logged or shown as it is.
public struct AgentCLIInstall: Equatable, Sendable {
    public let agent: AIToolsAgent
    /// The first place, in the order of `PATH`, that leads to this copy.
    public let commandPath: String
    /// The file itself, with every link followed.
    public let realPath: String
    /// `nil` when no file next to the copy states it. The copy is never run to ask.
    public let version: String?
    public let owner: AgentCLIOwner
    /// Whether this is the copy `PATH` runs.
    public let isActive: Bool

    public init(
        agent: AIToolsAgent, commandPath: String, realPath: String,
        version: String?, owner: AgentCLIOwner, isActive: Bool
    ) {
        self.agent = agent
        self.commandPath = commandPath
        self.realPath = realPath
        self.version = version
        self.owner = owner
        self.isActive = isActive
    }
}

/// Who installed a copy, and so who updates it.
public enum AgentCLIOwner: Equatable, Sendable {
    case homebrewFormula(String)
    case homebrewCask(String)
    /// A global package of the npm whose prefix this is.
    case npm(prefix: String)
    case vendorInstaller
    /// An app that keeps its own copy.
    case application(String)
    /// No link to an installer can be trusted, so no action may be offered.
    case notEstablished(AgentCLIUnknownOwner)
}

public enum AgentCLIUnknownOwner: CaseIterable, Equatable, Sendable {
    case projectFolder
    case versionManager
    /// The place is one of a known installer, but what lies there is not this agent's package.
    case packageNotConfirmed
    case unknownLocation
}
