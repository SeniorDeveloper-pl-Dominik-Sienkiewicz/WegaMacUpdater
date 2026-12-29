import Foundation

/// Lists the skills in the folders Claude Code and the Skills CLI use, and tells each one's origin
/// from the files alone. Nothing is written or locked and no process is started. Skills of Codex and
/// Cursor, their plugins included, are not listed here.
public struct SkillInventory: Sendable {
    /// Holds paths of this Mac, so it is kept in memory only.
    public struct Listing: Equatable, Sendable {
        public internal(set) var skills: [AIToolsSkill] = []
        /// Skills the client itself brings and replaces: they are shown without any action.
        public internal(set) var managed: [AIToolsSkill] = []
        public internal(set) var problems: [Problem] = []
    }

    public enum Place: Equatable, Sendable {
        /// An entry of a skills folder that could not be followed to a skill.
        case entry(name: String, agent: AIToolsAgent?)
        /// A whole skills folder; `agent == nil` is the shared one.
        case folder(agent: AIToolsAgent?)
        case lock
        case pluginList
        case plugin(AIToolsPluginIdentity)
    }

    public enum Reason: Equatable, Sendable {
        case brokenLink
        case outsideAllowedFolders
        case noPermission
        case unreadable
        case unknownFormat
        /// The plugin names places of its own for skills, so its list may be incomplete.
        case otherSkillPlaces
    }

    public struct Problem: Equatable, Sendable {
        public let place: Place
        public let reason: Reason
    }

    private let home: URL

    public init(home: URL) {
        self.home = home
    }

    /// The user's own folders and the skills of Claude Code's plugins of the user's scope.
    public func global() async throws -> Listing {
        var listing = Listing()
        let files = ClaudeProfileFiles(root: home)
        guard let root = Self.root(of: files, at: home, into: &listing) else { return listing }
        let plugins = installedPlugins(into: &listing)
        var scan = Scan(files: files, root: root, plugins: plugins)
        scan.lock = Self.lock(".agents/.skill-lock.json", version: 3, in: root, files: files, into: &listing)
        try scan.folders(into: &listing)
        for plugin in plugins {
            try Task.checkCancellation()
            Self.skills(of: plugin, files: ClaudeProfileFiles(home: home), into: &listing)
        }
        return listing
    }

    /// The skills of the one project the caller names, with that project's own lock.
    public func project(at folder: URL) async throws -> Listing {
        var listing = Listing()
        let files = ClaudeProfileFiles(root: folder)
        guard let root = Self.root(of: files, at: folder, into: &listing) else { return listing }
        var scan = Scan(files: files, root: root, plugins: [])
        scan.lock = Self.lock("skills-lock.json", version: 2, in: root, files: files, into: &listing)
        try scan.folders(into: &listing)
        return listing
    }

    // MARK: - plugins

    private struct Plugin {
        let identity: AIToolsPluginIdentity
        let install: ClaudeProfileFiles.Folder
    }

    private func installedPlugins(into listing: inout Listing) -> [Plugin] {
        let files = ClaudeProfileFiles(home: home)
        let installed: ClaudeInstalledPlugins
        do {
            installed = try ClaudeInstalledPlugins.decode(files.read(.pluginList))
        } catch let refusal as ClaudeProfileFiles.Refusal {
            Self.report(refusal, at: .pluginList, into: &listing)
            return []
        } catch {
            listing.problems.append(Problem(place: .pluginList, reason: .unknownFormat))
            return []
        }
        var plugins: [Plugin] = []
        for entry in installed.entries {
            guard case .plugin(let identity) = entry.id, let path = entry.installPath else { continue }
            do throws(ClaudeProfileFiles.Refusal) {
                plugins.append(Plugin(identity: identity, install: try files.folder(at: path)))
            } catch {
                // An install the list names must be there, unlike the `skills` folder inside it.
                Self.report(error == .missing ? .unreadable : error, at: .plugin(identity), into: &listing)
            }
        }
        return plugins
    }

    private static func skills(of plugin: Plugin, files: ClaudeProfileFiles, into listing: inout Listing) {
        let place = Place.plugin(plugin.identity)
        let manifest = files.manifest(ofPluginAt: ".", in: plugin.install)
        if manifest == nil {
            listing.problems.append(Problem(place: place, reason: .unreadable))
        } else if manifest?["skills"] != nil {
            listing.problems.append(Problem(place: place, reason: .otherSkillPlaces))
        }
        do throws(ClaudeProfileFiles.Refusal) {
            let directory = try files.folder("skills", in: plugin.install)
            for name in try visibleNames(in: directory, files: files) {
                do throws(ClaudeProfileFiles.Refusal) {
                    let folder = try files.folder("skills/\(name)", in: plugin.install)
                    guard try holdsSkill(folder, files: files) else { continue }
                    listing.skills.append(AIToolsSkill(
                        name: name, agent: .claudeCode, origin: .plugin(plugin.identity),
                        folder: folder.path, isLink: isLink(directory.path + "/" + name)
                    ))
                } catch {
                    if error != .missing || isLink(directory.path + "/" + name) {
                        report(error, at: place, into: &listing)
                    }
                }
            }
        } catch {
            report(error, at: place, into: &listing)
        }
    }

    // MARK: - skills folders

    /// The user's own folders, or a project's: both keep them at the same relative places.
    private struct Scan {
        let files: ClaudeProfileFiles
        let root: ClaudeProfileFiles.Folder
        let plugins: [Plugin]
        var lock: Lock = .entries([:])
        private var shared: String?
        private var claude: String?

        init(files: ClaudeProfileFiles, root: ClaudeProfileFiles.Folder, plugins: [Plugin]) {
            self.files = files
            self.root = root
            self.plugins = plugins
        }

        mutating func folders(into listing: inout Listing) throws {
            let sharedFolder = skillsFolder(".agents/skills", agent: nil, into: &listing)
            let claudeFolder = skillsFolder(".claude/skills", agent: .claudeCode, into: &listing)
            shared = sharedFolder?.path
            claude = claudeFolder?.path
            if let sharedFolder {
                try entries(of: sharedFolder, agent: nil, into: &listing)
            }
            if let claudeFolder {
                try entries(of: claudeFolder, agent: .claudeCode, into: &listing)
            }
        }

        private func skillsFolder(
            _ relative: String, agent: AIToolsAgent?, into listing: inout Listing
        ) -> ClaudeProfileFiles.Folder? {
            do throws(ClaudeProfileFiles.Refusal) {
                return try files.folder(at: root.path + "/" + relative)
            } catch {
                if error != .missing || SkillInventory.isLink(root.path + "/" + relative) {
                    SkillInventory.report(error, at: .folder(agent: agent), into: &listing)
                }
                return nil
            }
        }

        private func entries(
            of directory: ClaudeProfileFiles.Folder, agent: AIToolsAgent?, into listing: inout Listing
        ) throws {
            do {
                for name in try SkillInventory.visibleNames(in: directory, files: files) {
                    try Task.checkCancellation()
                    // Claude Code keeps what claude.ai syncs two levels down.
                    if agent == .claudeCode, name == "synced" {
                        synced(directory.path + "/" + name, into: &listing)
                    } else if let skill = skill(name, in: directory.path, agent: agent, into: &listing) {
                        listing.skills.append(skill)
                    }
                }
            } catch let refusal as ClaudeProfileFiles.Refusal {
                SkillInventory.report(refusal, at: .folder(agent: agent), into: &listing)
            }
        }

        private func synced(_ path: String, into listing: inout Listing) {
            do throws(ClaudeProfileFiles.Refusal) {
                let synced = try files.folder(at: path)
                for bucket in try SkillInventory.visibleNames(in: synced, files: files) {
                    let skills: ClaudeProfileFiles.Folder
                    do throws(ClaudeProfileFiles.Refusal) {
                        skills = try files.folder(at: synced.path + "/" + bucket)
                    } catch {
                        guard error == .missing else { throw error }
                        continue
                    }
                    for name in try SkillInventory.visibleNames(in: skills, files: files) {
                        if let skill = skill(name, in: skills.path, agent: .claudeCode, into: &listing) {
                            listing.managed.append(AIToolsSkill(
                                name: skill.name, agent: skill.agent, origin: nil,
                                folder: skill.folder, isLink: skill.isLink
                            ))
                        }
                    }
                }
            } catch {
                SkillInventory.report(error, at: .folder(agent: .claudeCode), into: &listing)
            }
        }

        /// `nil` for what is no skill: a plain file, or a folder without `SKILL.md`.
        private func skill(
            _ name: String, in directory: String, agent: AIToolsAgent?, into listing: inout Listing
        ) -> AIToolsSkill? {
            let path = directory + "/" + name
            let isLink = SkillInventory.isLink(path)
            do throws(ClaudeProfileFiles.Refusal) {
                let folder = try files.folder(at: path)
                guard try SkillInventory.holdsSkill(folder, files: files) else { return nil }
                return AIToolsSkill(
                    name: name, agent: agent, origin: origin(of: folder), folder: folder.path, isLink: isLink
                )
            } catch {
                if error != .missing || isLink {
                    SkillInventory.report(error, at: .entry(name: name, agent: agent), into: &listing)
                }
                return nil
            }
        }

        // MARK: origin

        /// Judged by where the skill really lies, so that every link to it gets the same answer.
        private func origin(of folder: ClaudeProfileFiles.Folder) -> AIToolsSkillOrigin? {
            if let plugin = plugins.first(where: { folder.path.hasPrefix($0.install.path + "/") }) {
                return .plugin(plugin.identity)
            }
            let url = URL(filePath: folder.path, directoryHint: .notDirectory)
            let parent = url.deletingLastPathComponent().path
            let isShared = parent == shared
            let isOwnOfClaude = !isShared && parent == claude
            if case .entries(let entries) = lock, isShared || isOwnOfClaude {
                let matching = entries.filter { SkillInventory.folderName(of: $0.key) == url.lastPathComponent }
                    .map(\.value)
                    .filter { isShared || $0.isCopy }
                if matching.count > 1 { return nil }
                if let entry = matching.first {
                    return .skillsCLI(source: entry.source, folderHash: entry.folderHash)
                }
            }
            if let repository = repository(holding: folder.path) {
                return .gitCopy(repository: repository)
            }
            // The shared folder is filled by installers, so an entry no lock names tells nothing there;
            // neither does a folder reached through a link from elsewhere, or a plugin kept as a skill.
            guard isOwnOfClaude, case .entries = lock,
                  !FileManager.default.fileExists(atPath: folder.path + "/.claude-plugin/plugin.json") else {
                return nil
            }
            return .copiedFolder
        }

        /// The nearest folder with a `.git`, no higher than the folder the scan is allowed in.
        private func repository(holding path: String) -> String? {
            var url = URL(filePath: path, directoryHint: .notDirectory)
            while url.path == root.path || url.path.hasPrefix(root.path + "/") {
                var status = stat()
                if lstat(url.path + "/.git", &status) == 0 { return url.path }
                if url.path == root.path { break }
                url.deleteLastPathComponent()
            }
            return nil
        }
    }

    // MARK: - lock

    private struct LockEntry {
        let source: String?
        let folderHash: String?
        let isCopy: Bool
    }

    private enum Lock {
        case entries([String: LockEntry])
        case unreadable
    }

    private static func lock(
        _ relative: String, version: Int, in root: ClaudeProfileFiles.Folder,
        files: ClaudeProfileFiles, into listing: inout Listing
    ) -> Lock {
        let data: Data
        do throws(ClaudeProfileFiles.Refusal) {
            data = try files.read(relative, in: root)
        } catch {
            if error != .missing {
                report(error, at: .lock, into: &listing)
            } else if isLink(root.path + "/" + relative) {
                listing.problems.append(Problem(place: .lock, reason: .brokenLink))
            } else {
                return .entries([:])
            }
            return .unreadable
        }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object["version"] as? Int == version,
              let skills = object["skills"] as? [String: [String: Any]] else {
            listing.problems.append(Problem(place: .lock, reason: .unknownFormat))
            return .unreadable
        }
        return .entries(skills.mapValues(lockEntry))
    }

    private static func lockEntry(_ fields: [String: Any]) -> LockEntry {
        // A project lock may hash `SKILL.md` alone, which says nothing about the folder.
        let hash = fields["computedHashScope"] as? String == "skill-file"
            ? nil
            : (fields["skillFolderHash"] ?? fields["computedHash"]) as? String
        return LockEntry(
            source: fields["sourceType"] as? String == "github"
                ? (fields["source"] as? String).flatMap(gitHubAddress)
                : nil,
            folderHash: hash?.isEmpty == false ? hash : nil,
            isCopy: fields["installMode"] as? String == "copy"
        )
    }

    /// Only a plain `owner/repository` is shown: any other source may hold a password, a token or a
    /// path of this Mac.
    private static func gitHubAddress(_ source: String) -> String? {
        let parts = source.split(separator: "/", omittingEmptySubsequences: false)
        let isPlain = parts.count == 2 && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }
        }
        return isPlain ? "github.com/\(source)" : nil
    }

    /// The folder the Skills CLI gives a skill of this name. Its rule for names that are not ASCII is
    /// not known here, so such a name matches only a folder of the same spelling.
    private static func folderName(of key: String) -> String {
        guard key.allSatisfy(\.isASCII) else { return key }
        let replaced = key.lowercased().replacing(/[^a-z0-9._]+/, with: "-")
        return String(replaced.trimmingCharacters(in: CharacterSet(charactersIn: ".-")).prefix(255))
    }

    // MARK: - files

    private static func root(
        of files: ClaudeProfileFiles, at url: URL, into listing: inout Listing
    ) -> ClaudeProfileFiles.Folder? {
        do throws(ClaudeProfileFiles.Refusal) {
            return try files.folder(at: url.path)
        } catch {
            report(error, at: .folder(agent: nil), into: &listing)
            return nil
        }
    }

    /// Hidden entries, such as a client's `.trash`, are not listed.
    private static func visibleNames(
        in folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles
    ) throws(ClaudeProfileFiles.Refusal) -> [String] {
        try files.names(in: folder).filter { !$0.hasPrefix(".") }.sorted()
    }

    private static func holdsSkill(
        _ folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles
    ) throws(ClaudeProfileFiles.Refusal) -> Bool {
        try files.names(in: folder).contains { $0.lowercased() == "skill.md" }
    }

    private static func isLink(_ path: String) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
    }

    /// A list or a lock that is not there is no problem; a link that leads nowhere is one.
    private static func report(_ refusal: ClaudeProfileFiles.Refusal, at place: Place, into listing: inout Listing) {
        let reason: Reason? = switch refusal {
        case .missing:
            switch place {
            case .entry, .folder: .brokenLink
            case .lock, .pluginList, .plugin: nil
            }
        case .noPermission: .noPermission
        case .outside: .outsideAllowedFolders
        case .notRegular, .tooLarge, .unreadable: .unreadable
        }
        if let reason { listing.problems.append(Problem(place: place, reason: reason)) }
    }
}
