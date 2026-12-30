import Foundation

/// Compares an install with the revision it was made from, where this Mac still holds that revision:
/// in the Git objects of a cloned catalog, or in a catalog copy stamped with that very revision. When
/// a refresh took the revision away, what Wega saved of it before that refresh stands in.
extension AIToolsClaudePlanning {
    private typealias Snapshots = AIToolsSkillLocalChanges

    struct Original {
        let mode: AIToolsSkillLocalChanges.FileMode
        let hash: String
    }

    struct NoBasis: Error {}

    private struct RevisionMissing: Error {}

    static let timeLimit: TimeInterval = 20
    private static let convertingAttributes = ["filter", "ident", "working-tree-encoding"]
    /// What Claude Code writes into its own copy.
    private static let ownMarks: Set<String> = [".in_use", ".orphaned_at"]

    /// A file that was left out, a changed mode and a converted file do not show who made the
    /// difference, so they give `nil`.
    func hasLocalChanges(_ installs: [ClaudeInstalledPlugins.Entry], place: CatalogPlace?) async -> Bool? {
        guard let install = installs.agreed, let revision = install.facts.revision,
              let installed = folder(of: install), let place else { return nil }
        do {
            if ClaudeCatalogCopy.isGitClone(place.folder, files: reader.files) {
                guard let git = git() else { return nil }
                do {
                    return try await differs(installed, fromCommit: revision, at: place.path, in: place.folder, git: git)
                } catch is RevisionMissing {
                    return try differs(installed, fromSaved: install)
                }
            }
            guard let stamp = ClaudeCatalogCopy.revision(ofCatalogIn: place.folder, files: reader.files) else { return nil }
            guard AIToolsRevision.same(stamp, revision) else { return try differs(installed, fromSaved: install) }
            guard let source = place.pluginFolder(files: reader.files) else { return nil }
            let originals = try Self.files(in: source).mapValues {
                Original(mode: $0.mode, hash: Snapshots.hex(Snapshots.blobHash($0.content)))
            }
            let (edited, isCertain) = try Self.compare(installed, with: originals)
            return edited.isEmpty ? (isCertain ? false : nil) : true
        } catch {
            return nil
        }
    }

    private func differs(
        _ installed: ClaudeProfileFiles.Folder,
        fromCommit revision: String,
        at path: String?,
        in catalog: ClaudeProfileFiles.Folder,
        git: URL
    ) async throws -> Bool? {
        guard let path else { throw try await failure(toRead: revision, git: git, in: catalog, within: Self.timeLimit) }
        let folder = try Self.repositoryFolder(path)
        let originals = try await originals(in: revision, at: folder, git: git, in: catalog)
        let (edited, isCertain) = try Self.compare(installed, with: originals)
        guard !edited.isEmpty else { return isCertain ? false : nil }
        guard edited.allSatisfy({ originals[$0] != nil }) else { return true }
        return try await convertedPaths(edited, at: folder, by: revision, git: git, in: catalog).isEmpty ? true : nil
    }

    private func differs(
        _ installed: ClaudeProfileFiles.Folder, fromSaved install: ClaudeInstalledPlugins.Entry
    ) throws -> Bool? {
        guard let key = originalsKey(of: install), let saved = savedOriginals?.files(for: key) else { return nil }
        let originals = try saved.mapValues { file in
            guard let mode = Snapshots.FileMode(rawValue: file.mode) else { throw NoBasis() }
            return Original(mode: mode, hash: file.hash)
        }
        let (edited, isCertain) = try Self.compare(installed, with: originals)
        guard !edited.isEmpty else { return isCertain ? false : nil }
        guard edited.allSatisfy({ saved[$0] != nil }) else { return true }
        return edited.contains { saved[$0]?.isConverted == true } ? nil : true
    }

    /// `edited` holds the files whose content is not the original's and those that were added.
    private static func compare(
        _ installed: ClaudeProfileFiles.Folder, with originals: [String: Original]
    ) throws -> (edited: [String], isCertain: Bool) {
        guard !originals.isEmpty else { throw NoBasis() }
        let present = try files(in: installed)
        var edited: [String] = []
        var isCertain = originals.keys.allSatisfy { present[$0] != nil }
        for (path, file) in present where !Snapshots.isFinderFile(path) {
            guard let original = originals[path] else {
                // Python writes these when a script of the plugin runs.
                if path.split(separator: "/").contains("__pycache__") { isCertain = false } else { edited.append(path) }
                continue
            }
            let holdsOriginal = [file.content, Snapshots.withUnixLineEndings(file.content)].map {
                Snapshots.hex(Snapshots.blobHash($0)) == original.hash
            }
            if holdsOriginal[0], file.mode == original.mode { continue }
            // A copy may hold the file a link led to.
            if holdsOriginal.contains(true) || (file.mode == .link) != (original.mode == .link) {
                isCertain = false
            } else {
                edited.append(path)
            }
        }
        return (edited.sorted(), isCertain)
    }

    private static func files(in folder: ClaudeProfileFiles.Folder) throws -> [String: Snapshots.File] {
        let snapshot = try Snapshots.snapshot(of: folder.path)
        guard !snapshot.holdsGitData else { throw NoBasis() }
        let content = snapshot.files.filter { file in
            !ownMarks.contains(String(file.path.prefix { $0 != "/" }))
        }
        return Dictionary(content.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Git

    /// The folder of a plugin as Git names it, from the top of the repository.
    static func repositoryFolder(_ path: String) throws -> String {
        let parts = path.split(separator: "/").filter { $0 != "." }
        guard !CleanupPathText.isAbsolute(path), !parts.contains("..") else { throw NoBasis() }
        return parts.joined(separator: "/")
    }

    func originals(
        in revision: String, at folder: String, git: URL, in repository: ClaudeProfileFiles.Folder,
        within limit: TimeInterval = Self.timeLimit
    ) async throws -> [String: Original] {
        // A listing cut between two files would look whole, so the output is read to its end.
        let command = ["ls-tree", "-r", "-z", "\(revision):\(folder)"]
        let listing = try await run(git, repository, command, within: limit, drainLimit: nil)
        if listing.exitCode == 0 { return try Self.originals(listing.stdout) }
        throw try await failure(toRead: revision, git: git, in: repository, within: limit)
    }

    /// `RevisionMissing` only when Git itself says that it does not have the revision.
    private func failure(
        toRead revision: String, git: URL, in repository: ClaudeProfileFiles.Folder, within limit: TimeInterval
    ) async throws -> any Error {
        let search = try await run(git, repository, ["rev-parse", "--verify", "--quiet", "\(revision)^{commit}"], within: limit)
        return search.exitCode == 1 ? RevisionMissing() : NoBasis()
    }

    /// Those of `paths`, given from `folder`, that Git converts by the rules of `revision`: such a file,
    /// for example one in large file storage, differs from its commit untouched. Git before 2.40 does
    /// not know `--source` and fails.
    func convertedPaths(
        _ paths: [String], at folder: String, by revision: String, git: URL, in repository: ClaudeProfileFiles.Folder,
        within limit: TimeInterval = Self.timeLimit
    ) async throws -> Set<String> {
        let prefix = folder.isEmpty ? "" : folder + "/"
        let command = ["check-attr", "-z", "--source=\(revision)"] + Self.convertingAttributes + ["--"] + paths.map { prefix + $0 }
        let output = try await run(git, repository, command, within: limit)
        let fields = output.stdout.split(separator: "\0", omittingEmptySubsequences: false)
        // Three fields for each path and attribute, and the empty one after the last terminator.
        guard output.exitCode == 0,
              fields.count == paths.count * Self.convertingAttributes.count * 3 + 1 else { throw NoBasis() }
        let converted = stride(from: 0, to: fields.count - 1, by: 3).filter {
            fields[$0 + 2] != "unspecified" && fields[$0 + 2] != "unset"
        }
        return Set(converted.map { String(fields[$0].dropFirst(prefix.count)) })
    }

    private static func originals(_ listing: String) throws -> [String: Original] {
        guard listing.hasSuffix("\0") else { throw NoBasis() }
        var result: [String: Original] = [:]
        for record in listing.split(separator: "\0") {
            let halves = record.split(separator: "\t", maxSplits: 1)
            let fields = halves.first?.split(separator: " ") ?? []
            guard halves.count == 2, fields.count == 3, let mode = Snapshots.FileMode(rawValue: String(fields[0])),
                  fields[1] == "blob", fields[2].count == 40, !halves[1].contains("\u{FFFD}") else { throw NoBasis() }
            result[String(halves[1])] = Original(mode: mode, hash: String(fields[2]))
        }
        return result
    }

    /// Asks only what Git answers from its objects and attributes, which runs no program the
    /// repository names. No protocol is allowed, so a missing object is never fetched.
    private func run(
        _ git: URL, _ repository: ClaudeProfileFiles.Folder, _ command: [String],
        within limit: TimeInterval, drainLimit: TimeInterval? = 2
    ) async throws -> ProcessResult {
        let options = [
            "--no-optional-locks", "--no-pager", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null",
            "-C", repository.path,
        ]
        var request = ProcessRequest(
            executableURL: git,
            arguments: options + command,
            environment: Self.environment(repository),
            inheritParentEnvironment: false,
            timeout: limit,
            idleTimeout: limit
        )
        request.standardInput = .nullDevice
        request.outputLogging = .suppressed
        request.outputDrainLimit = drainLimit
        // A diagnostics trace would record the paths.
        return try await UpdateDiagnostics.$current.withValue(nil) { [request] in
            try await runner.run(request)
        }
    }

    private static func environment(_ repository: ClaudeProfileFiles.Folder) -> [String: String] {
        [
            "PATH": "/usr/bin:/bin",
            "GIT_OPTIONAL_LOCKS": "0",
            "GIT_NO_LAZY_FETCH": "1",
            "GIT_NO_REPLACE_OBJECTS": "1",
            "GIT_ALLOW_PROTOCOL": "",
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CEILING_DIRECTORIES": URL(filePath: repository.path).deletingLastPathComponent().path,
        ]
    }
}
