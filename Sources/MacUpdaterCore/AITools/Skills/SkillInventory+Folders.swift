import Foundation

extension SkillInventory {
    /// The user's own folders, or a project's: both keep them at the same relative places.
    struct Scan {
        /// How many folders may group skills above one another.
        private static let categoryDepth = 3
        let files: ClaudeProfileFiles
        let root: ClaudeProfileFiles.Folder
        let plugins: [Plugin]
        /// `nil` when it is there and cannot be understood.
        var lock: SkillLock? = .empty
        private var shared: String?
        private var own: [(path: String, agent: AIToolsAgent)] = []

        init(files: ClaudeProfileFiles, root: ClaudeProfileFiles.Folder, plugins: [Plugin]) {
            self.files = files
            self.root = root
            self.plugins = plugins
        }

        mutating func folders(into listing: inout Listing) throws {
            let found = SkillInventory.skillFolders.map { place in
                (agent: place.agent, folder: skillsFolder(place.path, agent: place.agent, into: &listing))
            }
            shared = found.first { $0.agent == nil }?.folder?.path
            own = found.compactMap { place in
                guard let agent = place.agent, let folder = place.folder else { return nil }
                return (folder.path, agent)
            }
            for place in found {
                if let folder = place.folder {
                    try entries(of: folder, agent: place.agent, depth: 0, into: &listing)
                }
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
            of directory: ClaudeProfileFiles.Folder, agent: AIToolsAgent?, depth: Int,
            into listing: inout Listing
        ) throws {
            do {
                for name in try SkillInventory.visibleNames(in: directory, files: files) {
                    try Task.checkCancellation()
                    // Claude Code keeps what claude.ai syncs two levels down.
                    if agent == .claudeCode, name == "synced" {
                        synced(directory.path + "/" + name, into: &listing)
                    } else if let skill = skill(name, in: directory.path, agent: agent, into: &listing) {
                        listing.skills.append(skill)
                    } else if agent == .cursor, depth < Self.categoryDepth {
                        try category(directory.path + "/" + name, depth: depth + 1, into: &listing)
                    }
                }
            } catch let refusal as ClaudeProfileFiles.Refusal {
                SkillInventory.report(refusal, at: .folder(agent: agent), into: &listing)
            }
        }

        /// Cursor also reads skills grouped in folders below its own. A link is not walked into, so
        /// the walk cannot go round; what cannot be read was already said by `skill`.
        private func category(_ path: String, depth: Int, into listing: inout Listing) throws {
            guard !SkillInventory.isLink(path), let folder = try? files.folder(at: path),
                  (try? SkillInventory.holdsSkill(folder, files: files)) == false else { return }
            try entries(of: folder, agent: .cursor, depth: depth, into: &listing)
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
            let isDirectlyOwn = !isShared && own.contains { $0.path == parent }
            let isOwn = isDirectlyOwn
                || !isShared && own.contains { $0.agent == .cursor && folder.path.hasPrefix($0.path + "/") }
            if let lock, isShared || isDirectlyOwn {
                let matching = lock.entries(forFolder: url.lastPathComponent).filter { isShared || $0.isCopy }
                if matching.count > 1 { return nil }
                if let entry = matching.first { return entry.origin }
            }
            if let repository = repository(holding: folder.path) {
                return .gitCopy(repository: repository)
            }
            // The shared folder is filled by installers, so an entry no lock names tells nothing there;
            // neither does a folder reached through a link from elsewhere, or a plugin kept as a skill.
            guard isOwn, lock != nil,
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
}
