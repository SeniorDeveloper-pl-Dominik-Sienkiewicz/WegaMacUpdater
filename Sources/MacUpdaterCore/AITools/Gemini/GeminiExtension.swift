/// How an extension of Gemini CLI got onto this Mac, as its install record states it.
public enum GeminiExtensionInstall: Equatable, Sendable {
    case git
    case release
    case localCopy
    case link
    case unknown

    public var isRemote: Bool { self == .git || self == .release }
}

/// How much an extension brings; `nil` where its files do not tell.
public struct GeminiExtensionContents: Equatable, Sendable {
    public let mcpServers: Int?
    public let commands: Int?
    public let contextFiles: Int?
    public let hooks: Int?
    public let skills: Int?

    public init(mcpServers: Int?, commands: Int?, contextFiles: Int?, hooks: Int?, skills: Int?) {
        self.mcpServers = mcpServers
        self.commands = commands
        self.contextFiles = contextFiles
        self.hooks = hooks
        self.skills = skills
    }
}

/// One extension of Gemini CLI of the user's scope.
public struct GeminiExtension: Equatable, Sendable {
    public let name: String
    public let version: String
    public let install: GeminiExtensionInstall
    /// `nil` when it depends on the folder Gemini CLI is started in, or cannot be read.
    public let isEnabled: Bool?
    public let contents: GeminiExtensionContents

    public init(
        name: String, version: String, install: GeminiExtensionInstall,
        isEnabled: Bool?, contents: GeminiExtensionContents
    ) {
        self.name = name
        self.version = version
        self.install = install
        self.isEnabled = isEnabled
        self.contents = contents
    }
}

public struct GeminiExtensionList: Equatable, Sendable {
    public let extensions: [GeminiExtension]
    /// Folders that hold no extension Wega can read.
    public let unreadableCount: Int

    public init(extensions: [GeminiExtension], unreadableCount: Int) {
        self.extensions = extensions
        self.unreadableCount = unreadableCount
    }
}

public enum GeminiExtensionOutcome: Equatable, Sendable {
    case read(GeminiExtensionList)
    case notFound
    case failed(AIToolsCheckFailure)
}
