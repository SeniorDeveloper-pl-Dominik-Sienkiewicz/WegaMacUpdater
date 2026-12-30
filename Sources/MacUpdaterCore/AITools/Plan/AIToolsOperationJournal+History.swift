import Foundation

/// Gives the saved operations on AI tools to a screen that shows them.
public protocol AIToolsOperationHistoryReading: Sendable {
    func history() async -> AIToolsOperationHistory
}

public enum AIToolsOperationHistory: Equatable, Sendable {
    /// Oldest first.
    case loaded([AIToolsOperationHistoryEntry])
    /// The file is damaged or of another version, and stays as it is.
    case unreadable
}

public struct AIToolsOperationHistoryEntry: Equatable, Sendable, Identifiable {
    public let record: AIToolsOperationRecord
    public let state: AIToolsOperationState

    public var id: UUID { record.id }

    init(_ record: AIToolsOperationRecord, isRunning: Bool) {
        self.record = record
        state = switch (record.phase, record.outcome) {
        case (.undone, _): .undone
        case (_, let outcome?): .ended(outcome)
        case _ where isRunning: .running
        case (.planned, nil), (.copyMade, nil): .stoppedBeforeChange
        case (.running, nil), (.verifying, nil), (nil, nil): .unknown
        }
    }
}

public enum AIToolsOperationState: Equatable, Sendable {
    /// Wega works on it right now.
    case running
    /// Wega was closed before anything was replaced.
    case stoppedBeforeChange
    /// The command may have run, and nobody has told what it left behind.
    case unknown
    case ended(AIToolsOperationOutcome)
    case undone
}

extension AIToolsOperationJournal: AIToolsOperationHistoryReading {
    public func history() -> AIToolsOperationHistory {
        do {
            return .loaded(try operations().map { AIToolsOperationHistoryEntry($0, isRunning: running.contains($0.id)) })
        } catch {
            return .unreadable
        }
    }
}

extension AIToolsOperationRecord {
    /// The plugin this operation was for; `nil` when the saved item names none.
    public var plugin: AIToolsPluginIdentity? {
        guard case .plugin(let identity, _) = AIToolsItem(key: item),
              AIToolsCatalogName.isAccepted(identity.name), AIToolsCatalogName.isAccepted(identity.catalog)
        else { return nil }
        return identity
    }

    /// The skill, uv tool, model or Gemini CLI extension this operation was for; `nil` for a plugin or an unknown item.
    public var changedItem: AIToolsItem? {
        guard let item = AIToolsItem(key: item) else { return nil }
        return switch item {
        case .skill, .uvTool, .model, .geminiExtension: item
        case .plugin, .agentCLI, .mcpServer, .editorExtension: nil
        }
    }
}
