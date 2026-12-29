import Foundation

/// What shows that Claude Code is on this Mac.
public struct AIToolsProbe: Equatable, Sendable {
    /// The `claude` command; only a refresh needs it.
    public let command: URL?
    /// Whether the plugin list exists, also when Wega may not read it.
    public let listExists: Bool

    public init(command: URL?, listExists: Bool) {
        self.command = command
        self.listExists = listExists
    }

    /// Either one is enough; a bare `~/.claude` folder is neither.
    public var isFound: Bool { command != nil || listExists }
}

public protocol AIToolsProbing: Sendable {
    func probe() -> AIToolsProbe
}

/// Looks for Claude Code with existence tests only; no file is opened.
public struct ClaudeCodeProbe: AIToolsProbing {
    private let files: ClaudeProfileFiles
    private let claudeCandidates: [URL]

    /// Without `claudeCandidates` the known places are tried, the first of them below `home`.
    public init(home: URL, claudeCandidates: [URL]? = nil) {
        files = ClaudeProfileFiles(home: home)
        self.claudeCandidates = claudeCandidates ?? BinaryLocator.claudeCandidates(home: home)
    }

    public func probe() -> AIToolsProbe {
        AIToolsProbe(
            command: BinaryLocator(claudeCandidates: claudeCandidates).locateClaude(),
            listExists: files.exists(.pluginList)
        )
    }
}
