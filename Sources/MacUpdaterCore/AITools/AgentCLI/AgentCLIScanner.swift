import Foundation

/// Finds the copies of the agent commands and who owns each. It reads links and the version files
/// next to a copy; it runs nothing and changes nothing.
public struct AgentCLIScanner: Sendable {
    struct Command {
        let agent: AIToolsAgent
        let name: String
        let npmPackage: String
        let formulas: Set<String>
        let casks: Set<String>
    }

    static let commands = [
        Command(
            agent: .claudeCode, name: "claude", npmPackage: "@anthropic-ai/claude-code",
            formulas: [], casks: ["claude-code"]
        ),
        Command(agent: .codex, name: "codex", npmPackage: "@openai/codex", formulas: ["codex"], casks: ["codex"]),
        Command(
            agent: .geminiCLI, name: "gemini", npmPackage: "@google/gemini-cli",
            formulas: ["gemini-cli"], casks: []
        ),
    ]

    private struct PackageManifest: Decodable {
        let name: String
        let version: String?
    }

    private let fileSystem: any CleanupFileSystem
    private let classifier: CleanupSourceClassifier
    private let projectFolders: [[String]]
    private let knownDirectories: [String]
    private let codexStandalone: [String]

    /// Without `knownDirectories` the places installers use are looked at besides `PATH`.
    public init(
        home: URL,
        brewPrefix: URL?,
        projectFolders: [URL] = [],
        knownDirectories: [URL]? = nil,
        fileSystem: (any CleanupFileSystem)? = nil
    ) {
        let disk = fileSystem ?? GuardedCleanupFileSystem(
            base: LiveCleanupFileSystem(),
            guard: ProtectedLocationGuard(home: home, mounts: LiveMountTable())
        )
        // Copies are judged by their real paths, so the places they are judged against are too.
        let real = { (url: URL) in (try? disk.realpath(url)) ?? url }
        self.fileSystem = disk
        classifier = CleanupSourceClassifier(home: real(home), brewPrefix: brewPrefix.map(real))
        codexStandalone = CleanupPathText.components(of: real(home.appending(path: ".codex/packages/standalone")).path)
        self.projectFolders = projectFolders.map { CleanupPathText.components(of: real($0).path) }
        self.knownDirectories = knownDirectories?.map(\.path)
            ?? BinaryLocator.claudeCandidates(home: home).map { $0.deletingLastPathComponent().path }
    }

    /// `searchPath` is the login shell's `PATH`, or `nil` when it was not read.
    public func scan(searchPath: [String]?) -> AgentCLIScan {
        var installs: [AgentCLIInstall] = []
        var unknownActive: Set<AIToolsAgent> = []
        for command in Self.commands {
            let found = copies(of: command, searchPath: searchPath)
            installs += found.installs
            if found.isActiveUnknown { unknownActive.insert(command.agent) }
        }
        return AgentCLIScan(installs: installs, agentsWithUnknownActive: unknownActive)
    }

    private func copies(
        of command: Command, searchPath: [String]?
    ) -> (installs: [AgentCLIInstall], isActiveUnknown: Bool) {
        // A relative entry of `PATH` means another folder in every shell, so it names no copy.
        let onPath = (searchPath ?? []).filter(CleanupPathText.isAbsolute)
        var installs: [AgentCLIInstall] = []
        var seen: Set<String> = []
        var isActiveUnknown = searchPath == nil
        var hasActive = false
        for (index, directory) in (onPath + knownDirectories).enumerated() {
            let path = URL(filePath: directory, directoryHint: .isDirectory)
                .appending(path: command.name, directoryHint: .notDirectory)
            let real: URL
            do {
                guard let target = try executable(at: path) else { continue }
                real = target
            } catch {
                // What lies here is not known, so neither is whether a later copy is the one run.
                if index < onPath.count, !hasActive { isActiveUnknown = true }
                continue
            }
            let isActive = index < onPath.count && !hasActive && !isActiveUnknown
            if index < onPath.count { hasActive = true }
            guard seen.insert(real.path).inserted else { continue }
            installs.append(install(of: command, at: path, real: real, isActive: isActive))
        }
        return (installs, isActiveUnknown)
    }

    /// The file `path` leads to, or `nil` when the shell would find no command there.
    private func executable(at path: URL) throws -> URL? {
        do {
            let real = try fileSystem.realpath(path)
            guard let entry = try fileSystem.entry(at: real), entry.kind == .file, entry.isExecutable
            else { return nil }
            return real
        } catch CleanupFileSystemError.notFound, CleanupFileSystemError.symlinkLoop {
            return nil
        }
    }

    private func install(of command: Command, at path: URL, real: URL, isActive: Bool) -> AgentCLIInstall {
        let (owner, version) = ownership(of: command, at: path, real: real)
        return AgentCLIInstall(
            agent: command.agent, commandPath: path.path, realPath: real.path,
            version: version.flatMap(Self.plainVersion), owner: owner, isActive: isActive
        )
    }

    private func ownership(of command: Command, at path: URL, real: URL) -> (AgentCLIOwner, String?) {
        let components = CleanupPathText.components(of: real.path)
        if projectFolders.contains(where: { CleanupSourceClassifier.isUnder(components, $0) }) {
            return (.notEstablished(.projectFolder), nil)
        }
        // A shim runs whichever version its manager selects, so its real path says nothing.
        let directory = path.deletingLastPathComponent()
        let shim = (try? fileSystem.realpath(directory))?.appending(path: command.name) ?? path
        if classifier.shimManager(ofCopyAt: shim) != nil {
            return (.notEstablished(.versionManager), nil)
        }
        if command.agent == .codex, CleanupSourceClassifier.isUnder(components, codexStandalone) {
            return codexInstallerOwnership(of: Array(components.dropFirst(codexStandalone.count)))
        }
        let source = classifier.classify(real)
        let pathVersion = CleanupVersionExtractor.version(fromRealpath: real, source: source)
        let unconfirmed: (AgentCLIOwner, String?) = (.notEstablished(.packageNotConfirmed), nil)
        switch source {
        case let .appManaged(owner):
            return (.application(owner), bundleVersion(of: command, in: components))
        case let .appBundle(name):
            return (.application(name), bundleVersion(of: command, in: components))
        case let .homebrewFormula(name):
            return command.formulas.contains(name) ? (.homebrewFormula(name), pathVersion) : unconfirmed
        case let .homebrewCask(token):
            // `claude-code@latest` is another channel of the `claude-code` cask.
            let base = String(token.prefix { $0 != "@" })
            return command.casks.contains(base) ? (.homebrewCask(token), pathVersion) : unconfirmed
        case .packageManager(.npm):
            return npmOwnership(of: command, in: components)
        case let .nativeVersionDirectory(tool):
            return tool == command.name ? (.vendorInstaller, pathVersion) : unconfirmed
        case .versionManager:
            return (.notEstablished(isLocalPackage(components) ? .projectFolder : .versionManager), nil)
        case .system, .standalone, .packageManager:
            return (.notEstablished(isLocalPackage(components) ? .projectFolder : .unknownLocation), nil)
        }
    }

    /// Codex's own installer keeps each release in `releases/<version>-<target>` of its folder.
    private func codexInstallerOwnership(of rest: [String]) -> (AgentCLIOwner, String?) {
        let targets = ["-aarch64-apple-darwin", "-x86_64-apple-darwin"]
        guard rest.count > 2, rest[0] == "releases", [["bin", "codex"], ["codex"]].contains(Array(rest.dropFirst(2))),
              let target = targets.first(where: rest[1].hasSuffix)
        else { return (.notEstablished(.packageNotConfirmed), nil) }
        return (.vendorInstaller, String(rest[1].dropLast(target.count)))
    }

    /// A global npm keeps its packages in `lib/node_modules`; a project keeps them in `node_modules`.
    private func isLocalPackage(_ components: [String]) -> Bool {
        guard let modules = components.firstIndex(of: "node_modules") else { return false }
        return modules == 0 || components[modules - 1] != "lib"
    }

    private func npmOwnership(of command: Command, in components: [String]) -> (AgentCLIOwner, String?) {
        let unconfirmed: (AgentCLIOwner, String?) = (.notEstablished(.packageNotConfirmed), nil)
        guard let modules = components.firstIndex(of: "node_modules"), modules > 0 else { return unconfirmed }
        let package = CleanupPathText.components(of: command.npmPackage)
        let end = modules + 1 + package.count
        guard components.count > end, Array(components[(modules + 1) ..< end]) == package,
              let data = contents("package.json", of: components[..<end]),
              let manifest = try? JSONDecoder().decode(PackageManifest.self, from: data),
              manifest.name == command.npmPackage
        else { return unconfirmed }
        return (.npm(prefix: "/" + components[..<(modules - 1)].joined(separator: "/")), manifest.version)
    }

    /// Only a bundle named after the command states the command's own version.
    private func bundleVersion(of command: Command, in components: [String]) -> String? {
        guard let bundle = components.firstIndex(of: "\(command.name).app"),
              let data = contents("Contents/Info.plist", of: components[...bundle]),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    private func contents(_ file: String, of folder: ArraySlice<String>) -> Data? {
        let root = URL(filePath: "/" + folder.joined(separator: "/"), directoryHint: .isDirectory)
        let files = ClaudeProfileFiles(root: root)
        return try? files.read(file, in: files.folder(at: root.path))
    }

    /// The text comes from another tool's file, so only the shape of a version passes.
    private static func plainVersion(_ text: String) -> String? {
        let allowed = CharacterSet(charactersIn: "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ.+-_")
        guard !text.isEmpty, text.count <= 64, text.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return text
    }
}
