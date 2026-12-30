import CryptoKit
import Foundation

/// Reads one skill of the shared folder with the record the Skills CLI keeps of it, and everything
/// around it that an update must leave as it is. It writes nothing and starts nothing.
struct SkillCLIReader: Sendable {
    struct Install: Equatable, Sendable {
        /// Absolute, with every link followed.
        let folder: String
        let lockFile: String
        /// The recorded hash, which the content on disk was found equal to.
        let revision: String
    }

    enum Record {
        case missing
        case unreadable
        case read(SkillLock, path: String)
    }

    private static let entryLimit = 100_000
    /// They come and go while a skill is used or looked at.
    private static let passing: Set<String> = [".git", "__pycache__", ".DS_Store"]

    let home: URL
    let environment: SkillCLIEnvironment

    // MARK: - the skill

    func install(of name: String) throws(AIToolsChangeBlock) -> Install {
        let folder = try sharedFolder() + "/" + name
        try requireFolder(folder)
        let (lock, lockFile) = try record()
        let entry = try Self.entry(of: name, in: lock)
        guard let hash = entry.folderHash else { throw .noBasis(.noRecord) }
        // The CLI records git's tree hash for GitHub and a hash of the content for any other host.
        guard hash.count == (entry.sourceType == "github" ? 40 : 64) else { throw .noBasis(.unsupportedRecord) }
        do throws(AIToolsSkillNoBasis) {
            try AIToolsSkillLocalChanges.match(folder: folder, record: hash)
        } catch {
            // The content hash leaves the installer's own omissions out, so only an edit changes it.
            throw error == .differsFromRecord && hash.count == 64 ? .localChanges : .noBasis(error)
        }
        return Install(folder: folder, lockFile: lockFile, revision: hash)
    }

    /// Whether the CLI holds its record right now, as it does while it writes.
    func isRecordInUse(_ install: Install) -> Bool {
        Self.kind(of: install.lockFile + ".lock") != nil
    }

    private static func entry(of name: String, in lock: SkillLock) throws(AIToolsChangeBlock) -> SkillLock.Entry {
        let found = lock.entries(forFolder: name)
        guard !found.isEmpty else { throw .noBasis(.noRecord) }
        guard found.count == 1, let entry = lock.entry(named: name), ["github", "git"].contains(entry.sourceType),
              entry.hasSkillPath, !entry.isPinned, !entry.isRenamed, !entry.isCopy else { throw .notSupported }
        return entry
    }

    // MARK: - what lies around it

    /// One line for each other skill, each other record, each link to the skill and the skill's source.
    func surroundings(of name: String, _ install: Install) throws(AIToolsChangeBlock) -> [String] {
        let (lock, _) = try record()
        guard let entry = lock.entry(named: name) else { throw .recordUnreadable }
        var lines = ["source\t" + entry.sourceFingerprint]
        lines += lock.fingerprints(except: name).map { "record\t\($0.key)\t\($0.value)" }
        do {
            let shared = try sharedFolder()
            for other in try FileManager.default.contentsOfDirectory(atPath: shared) where other != name && !Self.passing.contains(other) {
                lines.append("skill\t\(other)\t" + (try Self.fingerprint(of: shared + "/" + other)))
            }
            lines += try links(to: install.folder, name: name)
        } catch {
            throw error as? AIToolsChangeBlock ?? .unreadable
        }
        return lines.sorted()
    }

    /// Every link to the skill in the folders of the agents. Throws for an entry of the same name that
    /// an update would overwrite or delete, since no private copy holds it.
    private func links(to folder: String, name: String) throws -> [String] {
        let folders = SkillCLIFolders(home: home.path, environment: environment)
        let location = SkillGroupsCanonicalLocation(bounds: [folder])
        var lines: [String] = []
        for (places, keepsLinks) in [(folders.linked, true), (folders.cleared, false)] {
            for place in places {
                if let kind = Self.kind(of: place + "/" + name) {
                    guard keepsLinks, kind == S_IFLNK, (try? location.resolve(place + "/" + name)) == folder else {
                        throw AIToolsChangeBlock.notSupported
                    }
                }
                guard Self.kind(of: place) != nil else { continue }
                for entry in try FileManager.default.contentsOfDirectory(atPath: place) {
                    let path = place + "/" + entry
                    guard Self.kind(of: path) == S_IFLNK, (try? location.resolve(path)) == folder else { continue }
                    lines.append("link\t\(path)\t" + (try FileManager.default.destinationOfSymbolicLink(atPath: path)))
                }
            }
        }
        return lines
    }

    /// Told from the names, kinds, sizes and times of the files, so that no other skill is opened.
    private static func fingerprint(of root: String) throws -> String {
        var hash = SHA256()
        var pending = [root]
        var count = 0
        while let path = pending.popLast() {
            count += 1
            var status = stat()
            guard count <= entryLimit, lstat(path, &status) == 0 else { throw AIToolsChangeBlock.unreadable }
            var line = "\(path.dropFirst(root.count))\0\(status.st_mode)\0"
            switch status.st_mode & S_IFMT {
            case S_IFDIR:
                let names = try FileManager.default.contentsOfDirectory(atPath: path)
                pending += names.filter { !passing.contains($0) }.sorted().map { path + "/" + $0 }
            case S_IFLNK:
                line += try FileManager.default.destinationOfSymbolicLink(atPath: path)
            default:
                line += "\(status.st_ino)\0\(status.st_size)\0\(status.st_mtimespec.tv_sec)\0\(status.st_mtimespec.tv_nsec)"
            }
            hash.update(data: Data((line + "\0").utf8))
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - places

    func lock() -> Record {
        let place = environment.path("XDG_STATE_HOME").map { $0 + "/skills" } ?? home.path + "/.agents"
        let files = ClaudeProfileFiles(root: URL(filePath: place, directoryHint: .isDirectory))
        do throws(ClaudeProfileFiles.Refusal) {
            let folder = try files.folder(at: place)
            let path = folder.path + "/.skill-lock.json"
            guard let kind = Self.kind(of: path) else { return .missing }
            // The CLI would put a plain file in the place of a link.
            guard kind == S_IFREG, let lock = SkillLock(try files.read(".skill-lock.json", in: folder), kind: .shared)
            else { return .unreadable }
            return .read(lock, path: path)
        } catch {
            return error == .missing ? .missing : .unreadable
        }
    }

    private func record() throws(AIToolsChangeBlock) -> (SkillLock, String) {
        guard case .read(let lock, let path) = lock() else { throw .recordUnreadable }
        return (lock, path)
    }

    /// The CLI was not tried with a shared folder that is a link, so each step has to be a real folder.
    private func sharedFolder() throws(AIToolsChangeBlock) -> String {
        guard let root = try? ClaudeProfileFiles(root: home).folder(at: home.path) else { throw .unreadable }
        for step in ["/.agents", "/.agents/skills"] { try requireFolder(root.path + step) }
        return root.path + "/.agents/skills"
    }

    private func requireFolder(_ path: String) throws(AIToolsChangeBlock) {
        switch Self.kind(of: path) {
        case S_IFDIR?: return
        case S_IFLNK?: throw .notSupported
        default: throw .itemMissing
        }
    }

    /// `nil` when nothing is there. What may not be looked at counts as present and of no known kind.
    private static func kind(of path: String) -> mode_t? {
        var status = stat()
        guard lstat(path, &status) == 0 else { return [ENOENT, ENOTDIR].contains(errno) ? nil : 0 }
        return status.st_mode & S_IFMT
    }
}
