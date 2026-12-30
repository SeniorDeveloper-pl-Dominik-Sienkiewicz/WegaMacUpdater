import Foundation

/// The closed environment Claude Code's own command runs in.
enum ClaudeCommandEnvironment {
    private static let passed: Set<String> = ["USER", "LOGNAME", "TMPDIR", "LANG", "SSH_AUTH_SOCK"]

    /// `own` is Wega's environment; only the variables the command needs are taken from it.
    static func variables(for command: URL, home: URL, own: [String: String]) -> [String: String] {
        var result = own.filter { passed.contains($0.key) }
        result["HOME"] = home.path
        result["PATH"] = "\(command.deletingLastPathComponent().path):\(SystemPaths.homebrewProcessPath)"
        result["GIT_TERMINAL_PROMPT"] = "0"
        result["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        result["DISABLE_TELEMETRY"] = "1"
        result["DISABLE_ERROR_REPORTING"] = "1"
        result["DISABLE_AUTOUPDATER"] = "1"
        return result
    }
}
