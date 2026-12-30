import Foundation

public enum AIToolsCodexPluginState: Equatable, Sendable {
    /// The configuration names it and its files are on this Mac.
    case installed
    /// The configuration names it and there is no copy of it.
    case notDownloaded
    /// A copy Codex synchronises from the account. Whether it is in use cannot be told from files.
    case remote
}

/// Why Wega never writes a plugin of Codex: `plugin marketplace upgrade` reinstalls every configured
/// plugin, and `plugin add` switches a disabled one on again, so neither updates one plugin.
public enum AIToolsCodexUpdateRoute: Equatable, Sendable {
    /// The user updates it in Codex.
    case redirect
    /// Codex keeps it up to date itself.
    case managedByCodex
}

public struct AIToolsCodexPlugin: Equatable, Sendable {
    public let identity: AIToolsPluginIdentity
    public let state: AIToolsCodexPluginState
    /// The version of the copy Codex loads; `nil` without a copy, or when its folder names no version.
    public let installedVersion: String?
    /// `nil` when the configuration does not tell.
    public let isEnabled: Bool?
    public let isClientManaged: Bool
    public let comparison: AIToolsComparison
    public let evidence: AIToolsEvidence
    /// The folder of the copy Codex loads, inside the plugin's cache folder.
    let activeDirectory: String?

    public var updateRoute: AIToolsCodexUpdateRoute? {
        if state == .notDownloaded { return nil }
        return isClientManaged ? .managedByCodex : .redirect
    }
}

public struct AIToolsCodexPlugins: Equatable, Sendable {
    public let plugins: [AIToolsCodexPlugin]
    /// Offered by a catalog on this Mac and not installed.
    public let available: [AIToolsPluginIdentity]
    /// Configured plugins whose key gives no name and catalog.
    public let unreadableKeyCount: Int
}

public enum AIToolsCodexPluginOutcome: Equatable, Sendable {
    case result(AIToolsCodexPlugins)
    case notFound
    case failed(AIToolsCheckFailure)
}

/// Reads Codex's plugins from its configuration, its plugin cache and the catalog copies on this Mac.
/// No process is started, nothing is written and no network is used.
public struct CodexPluginReader: Sendable {
    private static let clientCatalogs: Set<String> = [
        "openai-bundled", "openai-primary-runtime", "openai-curated", "openai-api-curated", "openai-curated-remote",
    ]
    private static let remoteMarker = ".codex-remote-plugin-install.json"

    /// Rooted at the home folder: a local catalog may lie anywhere in it.
    private let files: ClaudeProfileFiles
    private let home: URL

    public init(home: URL) {
        files = ClaudeProfileFiles(root: home)
        self.home = home
    }

    public func read() async throws -> AIToolsCodexPluginOutcome {
        let codex: ClaudeProfileFiles.Folder
        let config: [String: CodexConfigValue]
        let cached: [String: CachedPlugin]
        do throws(ClaudeProfileFiles.Refusal) {
            codex = try files.folder(at: home.appending(path: ".codex").path)
            config = try configuration(in: codex)
            cached = try cache(in: codex)
        } catch {
            switch error {
            case .missing: return .notFound
            case .noPermission: return .failed(.noPermission)
            case .outside, .notRegular, .tooLarge, .unreadable: return .failed(.damagedData)
            }
        }
        let configured = config["plugins"]?.fields ?? [:]
        let marketplaces = config["marketplaces"]?.fields ?? [:]

        let keys = Set(configured.keys).union(cached.filter { $0.value.isRemote }.keys)
        var catalogs: [String: CodexPluginCatalog] = [:]
        var plugins: [AIToolsCodexPlugin] = []
        var unreadableKeyCount = 0
        for key in keys.sorted() {
            try Task.checkCancellation()
            guard let identity = AIToolsPluginIdentity(key: key, scope: .user) else {
                unreadableKeyCount += 1
                continue
            }
            let catalog = catalogs[identity.catalog]
                ?? CodexPluginCatalog.open(identity.catalog, configured: marketplaces[identity.catalog], codex: codex, home: home, files: files)
            catalogs[identity.catalog] = catalog
            plugins.append(plugin(identity, settings: configured[key], copy: cached[key], catalog: catalog))
        }

        let listed = Set(marketplaces.keys).union(catalogs.keys).union(["openai-curated"])
        var available: [AIToolsPluginIdentity] = []
        for name in listed.sorted() {
            try Task.checkCancellation()
            let catalog = catalogs[name]
                ?? CodexPluginCatalog.open(name, configured: marketplaces[name], codex: codex, home: home, files: files)
            available += catalog.offeredNames
                .compactMap { AIToolsPluginIdentity(key: "\($0)@\(name)", scope: .user) }
                .filter { configured[$0.claudeKey] == nil && cached[$0.claudeKey] == nil }
        }
        return .result(AIToolsCodexPlugins(plugins: plugins, available: available, unreadableKeyCount: unreadableKeyCount))
    }

    // MARK: - configuration and cache

    private struct CachedPlugin {
        let directory: String?
        let isRemote: Bool
    }

    /// Empty when there is no file; a damaged one is never read as one without plugins.
    private func configuration(in codex: ClaudeProfileFiles.Folder) throws(ClaudeProfileFiles.Refusal) -> [String: CodexConfigValue] {
        let data: Data
        do throws(ClaudeProfileFiles.Refusal) {
            data = try files.read("config.toml", in: codex)
        } catch {
            guard error == .missing else { throw error }
            return [:]
        }
        guard let config = CodexConfigFile.decode(data) else { throw .unreadable }
        return config
    }

    /// The copies in `plugins/cache/<catalog>/<plugin>`, under the key `plugin@catalog`.
    private func cache(in codex: ClaudeProfileFiles.Folder) throws(ClaudeProfileFiles.Refusal) -> [String: CachedPlugin] {
        var cached: [String: CachedPlugin] = [:]
        let root: ClaudeProfileFiles.Folder
        do throws(ClaudeProfileFiles.Refusal) {
            root = try files.folder("plugins/cache", in: codex)
        } catch {
            guard error == .missing else { throw error }
            return [:]
        }
        for catalog in try folders(in: root) {
            for plugin in try folders(in: catalog.folder) {
                let names = try files.names(in: plugin.folder)
                let directory = Self.activeDirectory(of: try folders(in: plugin.folder).map(\.name))
                let isRemote = names.contains(Self.remoteMarker)
                if directory != nil {
                    cached["\(plugin.name)@\(catalog.name)"] = CachedPlugin(directory: directory, isRemote: isRemote)
                }
            }
        }
        return cached
    }

    /// The folders directly in `folder`; a file, or a link that leads elsewhere, is not one.
    private func folders(
        in folder: ClaudeProfileFiles.Folder
    ) throws(ClaudeProfileFiles.Refusal) -> [(name: String, folder: ClaudeProfileFiles.Folder)] {
        var folders: [(name: String, folder: ClaudeProfileFiles.Folder)] = []
        for name in try files.names(in: folder) where !name.hasPrefix(".") {
            do throws(ClaudeProfileFiles.Refusal) {
                folders.append((name, try files.folder(name, in: folder)))
            } catch {
                guard error == .missing || error == .outside else { throw error }
            }
        }
        return folders
    }

    /// As Codex 0.180.0 chooses: `local` if it is there, else the highest version.
    private static func activeDirectory(of names: [String]) -> String? {
        let names = names.filter { name in
            name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._+-".contains($0)) }
        }
        if names.contains("local") { return "local" }
        return names.max { first, second in
            if isSemantic(first), isSemantic(second) {
                compareVersions(first, second, scheme: .semver) == .orderedAscending
            } else {
                first < second
            }
        }
    }

    private static func isSemantic(_ text: String) -> Bool {
        text.range(of: #"\A[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?\z"#, options: .regularExpression) != nil
    }

    // MARK: - rows

    private func plugin(
        _ identity: AIToolsPluginIdentity,
        settings: CodexConfigValue?,
        copy: CachedPlugin?,
        catalog: CodexPluginCatalog
    ) -> AIToolsCodexPlugin {
        let state: AIToolsCodexPluginState = if copy == nil { .notDownloaded } else if settings == nil { .remote } else { .installed }
        let version = copy?.directory.flatMap { Self.namesNoVersion($0) ? nil : $0 }
        let enabled: Bool? = if let settings = settings?.fields {
            settings["enabled"].map(\.flag) ?? true
        } else {
            nil
        }
        let compared = AIToolsComparator.compare(
            [AIToolsInstalledFacts(version: version, gitCommitSha: nil)],
            with: catalog.offer(for: identity.name, files: files),
            catalogDate: nil
        )
        return AIToolsCodexPlugin(
            identity: identity,
            state: state,
            installedVersion: version,
            isEnabled: enabled,
            isClientManaged: copy?.isRemote == true || Self.clientCatalogs.contains(identity.catalog),
            comparison: compared.comparison,
            evidence: compared.evidence,
            activeDirectory: copy?.directory
        )
    }

    /// The names Codex gives a copy whose manifest states no version.
    private static func namesNoVersion(_ directory: String) -> Bool {
        directory == "local" || directory.hasPrefix("agent-plugins-")
    }
}
