import Foundation

public enum AIToolsSkillLocalState: Equatable, Sendable {
    case unchanged
    /// Files that differ from the commit of the user's own working copy, sorted by path. The paths are
    /// relative to the skill's folder and, like the folder, are kept in memory only.
    case changed([AIToolsSkillFileChange])
    case noBasis(AIToolsSkillNoBasis)

    public var allowsWrite: Bool { self == .unchanged }
}

public struct AIToolsSkillFileChange: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case added, removed, changed
    }

    public let path: String
    public let kind: Kind

    public init(path: String, kind: Kind) {
        self.path = path
        self.kind = kind
    }
}

/// Why it cannot be told whether a skill was changed.
public enum AIToolsSkillNoBasis: Error, Equatable, Sendable, CaseIterable {
    case originUnknown
    case managedByPlugin
    case noRecord
    case unsupportedRecord
    /// The installer leaves files out, so a different hash does not show that anyone edited the skill.
    case differsFromRecord
    case uncoveredFiles
    case unreadable
    case unsupportedContent
    case noGit
    case gitFailed
    case notCommitted
    case converted
}

/// Tells whether a skill still holds what was installed. It writes nothing and logs nothing.
public struct AIToolsSkillLocalChanges: Sendable {
    let runner: any ProcessRunning
    let git: URL?

    /// Without `git` a user's own working copy cannot be judged.
    public init(runner: any ProcessRunning = ProcessRunner(), git: URL?) {
        self.runner = runner
        self.git = git
    }

    public func state(of skill: AIToolsSkill) async -> AIToolsSkillLocalState {
        do {
            switch skill.origin {
            case nil: throw AIToolsSkillNoBasis.originUnknown
            case .plugin: throw AIToolsSkillNoBasis.managedByPlugin
            case .copiedFolder: throw AIToolsSkillNoBasis.noRecord
            case .skillsCLI(_, let record):
                try Self.match(folder: skill.folder, record: record)
                return .unchanged
            case .gitCopy(let repository):
                let changes = try await gitChanges(in: skill.folder, repository: repository)
                return changes.isEmpty ? .unchanged : .changed(changes)
            }
        } catch {
            return .noBasis(error as? AIToolsSkillNoBasis ?? .gitFailed)
        }
    }
}
