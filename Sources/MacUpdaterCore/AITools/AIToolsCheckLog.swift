import Foundation

/// The one log line of a finished plugin check: its cause or its numbers, never a name, a path or
/// content.
public enum AIToolsCheckLog {
    public static func line(for outcome: AIToolsCheckOutcome) -> String {
        let text = switch outcome {
        case .result(let result):
            "\(result.plugins.count) plugins, \(result.newerCount) newer, \(result.incompleteCount) damaged entries"
        case .notFound:
            "not found"
        case .failed(.noPermission):
            "no permission"
        case .failed(.damagedData):
            "damaged data"
        }
        return "Claude Code plugin check: \(text)"
    }
}
