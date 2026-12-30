import Foundation

/// An installed plugin of Codex and the folder its files lie in.
public struct MCPConfigPlugin: Equatable, Sendable {
    public let identity: AIToolsPluginIdentity
    public let folder: String

    public init(identity: AIToolsPluginIdentity, folder: String) {
        self.identity = identity
        self.folder = folder
    }
}

/// Reads the MCP servers that Claude Code, Codex and Gemini CLI are configured with. Only files are
/// read: no variable is expanded, no process started and nothing written or logged, and no client is
/// asked, because its own list can print secrets.
public struct MCPConfigReader: Sendable {
    private let home: URL
    private let system: URL

    /// `system` is the folder that the paths of the managed files start from.
    public init(home: URL, system: URL = URL(filePath: "/", directoryHint: .isDirectory)) {
        self.home = home
        self.system = system
    }

    /// `project` is the only project whose servers are read.
    public func claudeCode(project: URL?) async -> MCPConfigReading {
        var reading = MCPConfigReading(client: .claudeCode)
        reading.add(json(".claude.json", in: home, .claudeCode), from: .user, scope: .user)
        if let project {
            let local = content(".claude.json", in: home) { .local(of: project.path, from: $0) }
            reading.add(local, from: .local, scope: .local)
            reading.add(json(".mcp.json", in: project, .claudeCode, isServerFile: true), from: .project, scope: .project)
        }
        let managed = system.appending(path: "Library/Application Support/ClaudeCode", directoryHint: .isDirectory)
        reading.add(json("managed-mcp.json", in: managed, .claudeCode, isServerFile: true), from: .managed, scope: .managed)
        addClaudePlugins(to: &reading)
        return reading
    }

    /// `plugins` are the installed plugins as the reader of Codex's plugins found them.
    public func codex(project: URL?, plugins: [MCPConfigPlugin]) async -> MCPConfigReading {
        var reading = MCPConfigReading(client: .codex)
        reading.add(content(".codex/config.toml", in: home, MCPConfigContent.codex), from: .user, scope: .user)
        if let project {
            reading.add(content(".codex/config.toml", in: project, MCPConfigContent.codex), from: .project, scope: .project)
        }
        let managed = system.appending(path: "etc/codex", directoryHint: .isDirectory)
        reading.add(content("config.toml", in: managed, MCPConfigContent.codex), from: .managed, scope: .managed)
        let files = ClaudeProfileFiles(root: home.appending(path: ".codex", directoryHint: .isDirectory))
        let manifests = ["plugin.json", ".codex-plugin/plugin.json", ".claude-plugin/plugin.json", ".cursor-plugin/plugin.json"]
        for plugin in plugins {
            add(plugin, files: files, manifests: manifests, .codex, to: &reading)
        }
        return reading
    }

    public func geminiCLI(project: URL?) async -> MCPConfigReading {
        var reading = MCPConfigReading(client: .geminiCLI)
        reading.add(json(".gemini/settings.json", in: home, .geminiCLI), from: .user, scope: .user)
        if let project {
            reading.add(json(".gemini/settings.json", in: project, .geminiCLI), from: .project, scope: .project)
        }
        let managed = system.appending(path: "Library/Application Support/GeminiCli", directoryHint: .isDirectory)
        reading.add(json("system-defaults.json", in: managed, .geminiCLI), from: .managedDefaults, scope: .managed)
        reading.add(json("settings.json", in: managed, .geminiCLI), from: .managed, scope: .managed)
        reading.add(MCPConfigContent(state: extensionState()), from: .extensions, scope: .user)
        return reading
    }

    // MARK: - plugins

    private func addClaudePlugins(to reading: inout MCPConfigReading) {
        let files = ClaudeProfileFiles(home: home)
        let list: ClaudeInstalledPlugins
        do throws(ClaudeProfileFiles.Refusal) {
            let data = try files.read(.pluginList)
            guard let decoded = try? ClaudeInstalledPlugins.decode(data) else { throw .unreadable }
            list = decoded
        } catch {
            reading.add(MCPConfigContent(state: MCPConfigState(error)), from: .pluginList, scope: .user)
            return
        }
        var isComplete = list.otherScopes.isEmpty
        var plugins: [MCPConfigPlugin] = []
        for entry in list.entries {
            guard case .plugin(let identity) = entry.id, let folder = entry.installPath else {
                isComplete = false
                continue
            }
            let plugin = MCPConfigPlugin(identity: identity, folder: folder)
            if !plugins.contains(plugin) { plugins.append(plugin) }
        }
        reading.add(MCPConfigContent(state: isComplete ? .read : .incomplete), from: .pluginList, scope: .user)
        for plugin in plugins {
            let manifests = [".claude-plugin/plugin.json"]
            add(plugin, files: files, manifests: manifests, .claudeCode, to: &reading)
        }
    }

    private func add(
        _ plugin: MCPConfigPlugin,
        files: ClaudeProfileFiles,
        manifests: [String],
        _ client: MCPConfigEntry.Client,
        to reading: inout MCPConfigReading
    ) {
        let (identity, scope) = (plugin.identity, plugin.identity.scope)
        let folder: ClaudeProfileFiles.Folder
        do throws(ClaudeProfileFiles.Refusal) {
            folder = try files.folder(at: plugin.folder)
        } catch {
            reading.add(MCPConfigContent(state: MCPConfigState(error)), from: .pluginServers(identity), scope: scope, plugin: identity)
            return
        }
        let servers = content(".mcp.json", in: folder, files: files) { .json($0, for: client, isServerFile: true) }
        reading.add(servers, from: .pluginServers(identity), scope: scope, plugin: identity)
        // The first manifest that is there is the plugin's.
        let manifest = manifests.lazy
            .map { content($0, in: folder, files: files) { .json($0, for: client, isServerFile: false) } }
            .first { $0.state != .missing }
        reading.add(manifest ?? MCPConfigContent(state: .missing), from: .pluginManifest(identity), scope: scope, plugin: identity)
    }

    /// An extension has a name and no catalog, so `AIToolsMCPServer` cannot name it as the one that
    /// brings a server. Such servers are therefore announced and not listed.
    private func extensionState() -> MCPConfigState {
        let files = ClaudeProfileFiles(root: home)
        do throws(ClaudeProfileFiles.Refusal) {
            let folder = try files.folder(".gemini/extensions", in: files.folder(at: home.path))
            for name in try files.names(in: folder) where !bringsNoServer(name, in: folder, files: files) {
                return .incomplete
            }
            return .read
        } catch {
            return MCPConfigState(error)
        }
    }

    private struct InstallRecord: Decodable {
        let type: ClaudeTolerant<String>?
        let source: ClaudeTolerant<String>?
    }

    /// A linked extension has only its install record in its own folder; its manifest is in the
    /// folder the record names, which is read only inside the home folder and outside its protected locations.
    private func bringsNoServer(
        _ name: String,
        in folder: ClaudeProfileFiles.Folder,
        files: ClaudeProfileFiles
    ) -> Bool {
        func servers(_ path: String, in folder: ClaudeProfileFiles.Folder) -> MCPConfigContent {
            content(path, in: folder, files: files) { .json($0, for: .geminiCLI, isServerFile: false) }
        }
        do throws(ClaudeProfileFiles.Refusal) {
            let data = try files.read("\(name)/.gemini-extension-install.json", in: folder)
            if let record = try? JSONDecoder().decode(InstallRecord.self, from: data), record.type?.value == "link" {
                let source = record.source?.value ?? ""
                let locations = ProtectedLocationGuard(home: home, mounts: LiveMountTable())
                guard source.hasPrefix("/"),
                      (try? locations.readablePlace(of: URL(filePath: source, directoryHint: .isDirectory))) != nil
                else { return false }
                let linked = try files.folder(at: source)
                return servers("gemini-extension.json", in: linked) == MCPConfigContent(state: .read)
            }
        } catch {
            guard error == .missing else { return false }
            // No record, or a record of a link whose folder is gone.
            if (try? files.read("\(name)/.gemini-extension-install.json", in: folder)) != nil { return false }
        }
        let own = servers("\(name)/gemini-extension.json", in: folder)
        return own.state == .missing || own == MCPConfigContent(state: .read)
    }

    // MARK: - files

    private func json(
        _ path: String,
        in root: URL,
        _ client: MCPConfigEntry.Client,
        isServerFile: Bool = false
    ) -> MCPConfigContent {
        content(path, in: root) { .json($0, for: client, isServerFile: isServerFile) }
    }

    private func content(_ path: String, in root: URL, _ parse: (Data) -> MCPConfigContent) -> MCPConfigContent {
        let files = ClaudeProfileFiles(root: root)
        do throws(ClaudeProfileFiles.Refusal) {
            return content(path, in: try files.folder(at: root.path), files: files, parse)
        } catch {
            return MCPConfigContent(state: MCPConfigState(error))
        }
    }

    private func content(
        _ path: String,
        in folder: ClaudeProfileFiles.Folder,
        files: ClaudeProfileFiles,
        _ parse: (Data) -> MCPConfigContent
    ) -> MCPConfigContent {
        do throws(ClaudeProfileFiles.Refusal) {
            return parse(try files.read(path, in: folder))
        } catch {
            return MCPConfigContent(state: MCPConfigState(error))
        }
    }
}

private extension MCPConfigState {
    init(_ refusal: ClaudeProfileFiles.Refusal) {
        switch refusal {
        case .missing: self = .missing
        case .noPermission: self = .noPermission
        case .outside: self = .outside
        case .notRegular, .tooLarge, .unreadable: self = .damaged
        }
    }
}
