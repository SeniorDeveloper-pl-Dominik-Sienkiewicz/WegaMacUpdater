import Foundation

/// The one choice of who makes a change: by the kind of item, and for a skill by who installed it.
public struct AIToolsChangeProviders: Sendable {
    private let skillsCLI: SkillCLIChangeProvider
    private let gitCopies: SkillGitChangeProvider
    private let uvTools: UVToolChangeProvider
    private let models: OllamaChangeProvider
    private let restore: AIToolsRestoreProvider

    public init(
        skillsCLI: SkillCLIChangeProvider, gitCopies: SkillGitChangeProvider, uvTools: UVToolChangeProvider,
        models: OllamaChangeProvider, restore: AIToolsRestoreProvider
    ) {
        self.skillsCLI = skillsCLI
        self.gitCopies = gitCopies
        self.uvTools = uvTools
        self.models = models
        self.restore = restore
    }

    public func provider(for target: AIToolsChangeTarget) -> (any AIToolsChangeProviding)? {
        switch target {
        case .undo: restore
        case .update(let item): provider(reading: item)
        }
    }

    /// Who reads the item after an interrupted change, an undo included. `nil` for an item that is
    /// never changed this way.
    public func provider(reading item: AIToolsItem) -> (any AIToolsChangeProviding)? {
        switch item {
        case .skill: skillsCLI.isRecorded(item) ? skillsCLI : gitCopies
        case .uvTool: uvTools
        case .model: models
        case .plugin, .agentCLI, .mcpServer, .editorExtension, .geminiExtension: nil
        }
    }
}
