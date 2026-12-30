import Foundation

/// Lists the skills in the folders of Claude Code, Gemini CLI and Cursor and in the folder agents
/// share, and tells each one's origin from the files alone. Nothing is written or locked and no process
/// is started. Skills of Codex, and the ones plugins and extensions of other clients bring, are not
/// listed here.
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
        /// The folder the skills folders are looked for in, such as a project's.
        case root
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
        case folderNotFound
        case protectedLocation
        /// The plugin names places of its own for skills, so its list may be incomplete.
        case otherSkillPlaces
    }

    public struct Problem: Equatable, Sendable {
        public let place: Place
        public let reason: Reason
    }

    /// Where skills are kept, below the home folder and below a project alike; `agent == nil` is the
    /// shared folder.
    public static let skillFolders: [(path: String, agent: AIToolsAgent?)] = [
        (".agents/skills", nil), (".claude/skills", .claudeCode),
        (".gemini/skills", .geminiCLI), (".cursor/skills", .cursor),
    ]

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
        scan.lock = Self.lock(".agents/.skill-lock.json", kind: .shared, in: root, files: files, into: &listing)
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
        scan.lock = Self.lock("skills-lock.json", kind: .project, in: root, files: files, into: &listing)
        try scan.folders(into: &listing)
        return listing
    }

    // MARK: - plugins

    struct Plugin {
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

    // MARK: - lock

    private static func lock(
        _ relative: String, kind: SkillLock.Kind, in root: ClaudeProfileFiles.Folder,
        files: ClaudeProfileFiles, into listing: inout Listing
    ) -> SkillLock? {
        let data: Data
        do throws(ClaudeProfileFiles.Refusal) {
            data = try files.read(relative, in: root)
        } catch {
            if error != .missing {
                report(error, at: .lock, into: &listing)
            } else if isLink(root.path + "/" + relative) {
                listing.problems.append(Problem(place: .lock, reason: .brokenLink))
            } else {
                return .empty
            }
            return nil
        }
        guard let lock = SkillLock(data, kind: kind) else {
            listing.problems.append(Problem(place: .lock, reason: .unknownFormat))
            return nil
        }
        return lock
    }

    // MARK: - files

    private static func root(
        of files: ClaudeProfileFiles, at url: URL, into listing: inout Listing
    ) -> ClaudeProfileFiles.Folder? {
        do throws(ClaudeProfileFiles.Refusal) {
            return try files.folder(at: url.path)
        } catch {
            if error == .missing {
                listing.problems.append(Problem(place: .root, reason: .folderNotFound))
            } else {
                report(error, at: .root, into: &listing)
            }
            return nil
        }
    }

    /// Hidden entries, such as a client's `.trash`, are not listed.
    static func visibleNames(
        in folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles
    ) throws(ClaudeProfileFiles.Refusal) -> [String] {
        try files.names(in: folder).filter { !$0.hasPrefix(".") }.sorted()
    }

    static func holdsSkill(
        _ folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles
    ) throws(ClaudeProfileFiles.Refusal) -> Bool {
        try files.names(in: folder).contains { $0.lowercased() == "skill.md" }
    }

    static func isLink(_ path: String) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
    }

    /// A list or a lock that is not there is no problem; a link that leads nowhere is one.
    static func report(_ refusal: ClaudeProfileFiles.Refusal, at place: Place, into listing: inout Listing) {
        let reason: Reason? = switch refusal {
        case .missing:
            switch place {
            case .entry, .folder: .brokenLink
            case .root, .lock, .pluginList, .plugin: nil
            }
        case .noPermission: .noPermission
        case .outside: .outsideAllowedFolders
        case .notRegular, .tooLarge, .unreadable: .unreadable
        }
        if let reason { listing.problems.append(Problem(place: place, reason: reason)) }
    }
}
