/// One place where an agent finds a skill. A skill linked into the folders of two agents is two of
/// these with the same `folder`.
///
/// It holds paths of this Mac, so it is kept in memory only: never saved, logged or shown as it is.
public struct AIToolsSkill: Equatable, Sendable {
    /// The name of the entry in the skills folder.
    public let name: String
    /// The agent whose folder or plugin lists the skill; `nil` for the folder agents share.
    public let agent: AIToolsAgent?
    /// `nil` when what would tell the origin cannot be read.
    public let origin: AIToolsSkillOrigin?
    /// The absolute path of the skill's folder with every link followed.
    public let folder: String
    /// Whether the entry in the skills folder is a link to `folder`.
    public let isLink: Bool

    public init(name: String, agent: AIToolsAgent?, origin: AIToolsSkillOrigin?, folder: String, isLink: Bool) {
        self.name = name
        self.agent = agent
        self.origin = origin
        self.folder = folder
        self.isLink = isLink
    }
}

public enum AIToolsSkillOrigin: Equatable, Sendable {
    /// `source` is fit to be shown; `folderHash` is what the Skills CLI recorded at the install.
    case skillsCLI(source: String?, folderHash: String?)
    case plugin(AIToolsPluginIdentity)
    /// `repository` is the absolute path of the working copy that holds the skill.
    case gitCopy(repository: String)
    case copiedFolder
}
