import Foundation

/// The closed environment the Skills CLI runs in, and the places its variables move.
struct SkillCLIEnvironment: Sendable {
    private static let passed: Set<String> = ["USER", "LOGNAME", "TMPDIR", "LANG", "SSH_AUTH_SOCK"]
    /// They move the CLI's record and the folders of the agents.
    private static let places: Set<String> = ["XDG_STATE_HOME", "XDG_CONFIG_HOME", "CLAUDE_CONFIG_DIR", "CODEX_HOME"]

    private let own: [String: String]

    /// `own` is Wega's environment; only the variables the command needs are taken from it.
    init(own: [String: String]) {
        self.own = own.filter { name, value in
            Self.passed.contains(name) || (Self.places.contains(name) && Self.isPlainPath(value))
        }
    }

    func path(_ name: String) -> String? {
        Self.places.contains(name) ? own[name] : nil
    }

    func variables(node: URL, home: URL) -> [String: String] {
        own.merging([
            "HOME": home.path,
            "PATH": "\(node.deletingLastPathComponent().path):\(SystemPaths.homebrewProcessPath)",
            "GIT_TERMINAL_PROMPT": "0",
            "DISABLE_TELEMETRY": "1",
            "DO_NOT_TRACK": "1",
            "NODE_DISABLE_COMPILE_CACHE": "1",
        ]) { $1 }
    }

    /// The CLI cuts white space at the ends of some of these, so such a value could mean two places.
    private static func isPlainPath(_ value: String) -> Bool {
        CleanupPathText.isAbsolute(value) && !CleanupPathText.containsNUL(value)
            && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
