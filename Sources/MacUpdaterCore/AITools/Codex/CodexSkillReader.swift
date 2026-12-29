import Foundation

/// The skills Codex finds in its own folder and in its installed plugins. They hold paths of this
/// Mac, so they are kept in memory only.
public struct AIToolsCodexSkills: Equatable, Sendable {
    public let standalone: [AIToolsSkill]
    public let plugin: [AIToolsSkill]
    /// Brought by Codex itself or synchronised by it: listed, never changed.
    public let clientManaged: [AIToolsSkill]
    /// Links and skill folders that lead nowhere or to a place Wega does not open.
    public let unreadableCount: Int
}

/// Nothing is written, no process is started and no network is used.
public struct CodexSkillReader: Sendable {
    private static let clientFolders = [".system", "synced"]

    private struct Lock: Decodable {
        struct Entry: Decodable {
            let source: String?
            let skillFolderHash: String?
        }

        let version: Int
        let skills: [String: Entry]
    }

    private struct Place {
        let name: String
        let folder: ClaudeProfileFiles.Folder
        let isLink: Bool
    }

    private struct Found {
        var skills: [Place] = []
        var unreadableCount = 0
    }

    /// Rooted at the home folder: a skill may be a link into `~/.agents` or `~/.claude`.
    private let files: ClaudeProfileFiles
    private let home: URL

    public init(home: URL) {
        files = ClaudeProfileFiles(root: home)
        self.home = home
    }

    public func read(plugins: [AIToolsCodexPlugin]) async -> AIToolsCodexSkills {
        var standalone: [AIToolsSkill] = []
        var fromPlugins: [AIToolsSkill] = []
        var clientManaged: [AIToolsSkill] = []
        var unreadableCount = 0

        if let root = try? files.folder(at: home.appending(path: ".codex/skills").path) {
            let found = skills(in: root)
            let locked = lock()
            let shared = try? files.folder(at: home.appending(path: ".agents/skills").path)
            standalone = found.skills.map { skill in
                record(skill, origin: origin(of: skill, lock: locked, shared: shared))
            }
            unreadableCount += found.unreadableCount
            for name in Self.clientFolders {
                guard let folder = try? files.folder(name, in: root) else { continue }
                let found = skills(in: folder)
                clientManaged += found.skills.map { record($0, origin: nil) }
                unreadableCount += found.unreadableCount
            }
        }

        for plugin in plugins.sorted(by: { $0.identity.claudeKey < $1.identity.claudeKey }) where plugin.state == .installed {
            let found = skills(of: plugin)
            let records = found.skills.map { record($0, origin: .plugin(plugin.identity)) }
            if plugin.isClientManaged {
                clientManaged += records
            } else {
                fromPlugins += records
            }
            unreadableCount += found.unreadableCount
        }

        return AIToolsCodexSkills(
            standalone: standalone,
            plugin: fromPlugins,
            clientManaged: clientManaged,
            unreadableCount: unreadableCount
        )
    }

    private func record(
        _ skill: Place,
        origin: AIToolsSkillOrigin?
    ) -> AIToolsSkill {
        AIToolsSkill(name: skill.name, agent: .codex, origin: origin, folder: skill.folder.path, isLink: skill.isLink)
    }

    // MARK: - folders

    /// The entries of a skills folder that hold a `SKILL.md`, in the order of their names.
    private func skills(in root: ClaudeProfileFiles.Folder) -> Found {
        var found = Found()
        guard let names = try? files.names(in: root) else {
            found.unreadableCount = 1
            return found
        }
        for name in names.sorted() where !name.hasPrefix(".") && !Self.clientFolders.contains(name) {
            add(name, at: root.path + "/" + name, to: &found) { () throws(ClaudeProfileFiles.Refusal) in
                // From the home folder, so that a link may leave the skills folder.
                try files.folder(at: root.path + "/" + name)
            }
        }
        return found
    }

    private func add(
        _ name: String,
        at entry: String,
        to found: inout Found,
        open: () throws(ClaudeProfileFiles.Refusal) -> ClaudeProfileFiles.Folder
    ) {
        let isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: entry)) != nil
        do throws(ClaudeProfileFiles.Refusal) {
            let folder = try open()
            _ = try files.read("SKILL.md", in: folder)
            found.skills.append(Place(name: name, folder: folder, isLink: isLink))
        } catch {
            // A file beside the skills, or a folder without `SKILL.md`, is no skill.
            if isLink || error != .missing { found.unreadableCount += 1 }
        }
    }

    /// `skills` of the plugin, or the paths its manifest names in its place. No path leaves the copy.
    private func skills(of plugin: AIToolsCodexPlugin) -> Found {
        var found = Found()
        guard let directory = plugin.activeDirectory,
              let root = try? files.folder(at: home.appending(
                  path: ".codex/plugins/cache/\(plugin.identity.catalog)/\(plugin.identity.name)/\(directory)"
              ).path) else { return found }
        let manifest = CodexPluginCatalog.manifest(ofPluginIn: root, files: files)
        guard manifest.isReadable else {
            found.unreadableCount = 1
            return found
        }
        let named = manifest.fields["skills"]
        let paths = (named as? String).map { [$0] } ?? named as? [String]
        for path in paths ?? ["skills"] {
            do throws(ClaudeProfileFiles.Refusal) {
                let folder = try files.folder(path, in: root)
                if (try? files.read("SKILL.md", in: folder)) != nil {
                    found.skills.append(Place(name: URL(filePath: folder.path).lastPathComponent, folder: folder, isLink: false))
                    continue
                }
                for name in try files.names(in: folder).sorted() where !name.hasPrefix(".") {
                    add(name, at: folder.path + "/" + name, to: &found) { () throws(ClaudeProfileFiles.Refusal) in
                        try files.folder(name, in: folder)
                    }
                }
            } catch {
                if paths != nil || error != .missing { found.unreadableCount += 1 }
            }
        }
        return found
    }

    // MARK: - origin

    /// `nil` when the lock is there and cannot be read in its known form.
    private func lock() -> [String: Lock.Entry]? {
        do throws(ClaudeProfileFiles.Refusal) {
            let agents = try files.folder(at: home.appending(path: ".agents").path)
            let data = try files.read(".skill-lock.json", in: agents)
            guard let lock = try? JSONDecoder().decode(Lock.self, from: data), lock.version == 3 else { return nil }
            return lock.skills
        } catch {
            return error == .missing ? [:] : nil
        }
    }

    private func origin(
        of skill: Place,
        lock: [String: Lock.Entry]?,
        shared: ClaudeProfileFiles.Folder?
    ) -> AIToolsSkillOrigin? {
        guard let lock else { return nil }
        let folder = URL(filePath: skill.folder.path)
        let entry = lock[folder.lastPathComponent]
        if let entry, folder.deletingLastPathComponent().path == shared?.path {
            return .skillsCLI(source: Self.shown(entry.source), folderHash: entry.skillFolderHash)
        }
        // The lock names this skill, but not this folder: whether the CLI copied it here is not recorded.
        if lock[skill.name] != nil { return nil }
        var place = folder
        let homePath = (try? files.folder(at: home.path))?.path
        while place.path != homePath, place.path != "/" {
            if FileManager.default.fileExists(atPath: place.appending(path: ".git").path) {
                return .gitCopy(repository: place.path)
            }
            place.deleteLastPathComponent()
        }
        return .copiedFolder
    }

    /// Only `owner/repository`: another form may carry an address or a token.
    private static func shown(_ source: String?) -> String? {
        source?.range(of: #"\A[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)+\z"#, options: .regularExpression) == nil ? nil : source
    }
}
