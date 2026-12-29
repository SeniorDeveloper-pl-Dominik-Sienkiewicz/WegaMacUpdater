import Foundation
import WegaHelperKit

public struct ToolchainLocations: Equatable, Sendable {
    public var brew: URL?
    public var mas: URL?

    public init(brew: URL?, mas: URL?) {
        self.brew = brew
        self.mas = mas
    }
}

public struct BinaryLocator {
    public static let defaultBrewCandidates = SystemPaths.brewCandidates

    public static let defaultMasCandidates = SystemPaths.masCandidates

    /// The places of the `claude` command, in the order they are tried: Claude Code's own installer
    /// puts it below `home`.
    public static func claudeCandidates(home: URL) -> [URL] {
        [home.appending(path: ".local/bin/claude", directoryHint: .notDirectory)] + SystemPaths.claudeCandidates
    }

    private let fileManager: FileManager
    private let brewCandidates: [URL]
    private let masCandidates: [URL]
    private let claudeCandidates: [URL]

    public init(
        fileManager: FileManager = .default,
        brewCandidates: [URL] = Self.defaultBrewCandidates,
        masCandidates: [URL] = Self.defaultMasCandidates,
        claudeCandidates: [URL] = Self.claudeCandidates(home: FileManager.default.homeDirectoryForCurrentUser)
    ) {
        self.fileManager = fileManager
        self.brewCandidates = brewCandidates
        self.masCandidates = masCandidates
        self.claudeCandidates = claudeCandidates
    }

    public func locateBrew() -> URL? {
        firstExecutable(in: brewCandidates)
    }

    /// Homebrew's prefix — the directory holding `Caskroom` and `Cellar` — derived from the
    /// located `brew` (`<prefix>/bin/brew`). The link is deliberately not resolved: on Intel
    /// `/usr/local/bin/brew` points into `/usr/local/Homebrew`, while the prefix stays `/usr/local`.
    public func locateBrewPrefix() -> URL? {
        locateBrew()?.deletingLastPathComponent().deletingLastPathComponent()
    }

    public func locateMas() -> URL? {
        firstExecutable(in: masCandidates)
    }

    public func locateClaude() -> URL? {
        firstExecutable(in: claudeCandidates)
    }

    public func locateToolchain() -> ToolchainLocations {
        ToolchainLocations(brew: locateBrew(), mas: locateMas())
    }

    private func firstExecutable(in candidates: [URL]) -> URL? {
        candidates.first { fileManager.isExecutableFile(atPath: $0.path) }
    }
}
