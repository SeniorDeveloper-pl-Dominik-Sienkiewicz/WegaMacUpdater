import Foundation

/// Compares an install with the revision it was made from, where this Mac still holds that revision:
/// in the Git objects of a cloned catalog, or in a catalog copy stamped with that very revision.
extension AIToolsClaudePlanning {
    private typealias Snapshots = AIToolsSkillLocalChanges

    private struct Original {
        let mode: Snapshots.FileMode
        let hash: String
    }

    private struct NoBasis: Error {}

    private static let timeLimit: TimeInterval = 20
    private static let convertingAttributes = ["filter", "ident", "working-tree-encoding"]
    /// What Claude Code writes into its own copy.
    private static let ownMarks: Set<String> = [".in_use", ".orphaned_at"]

    /// A file that was left out, a changed mode and a converted file do not show who made the
    /// difference, so they give `nil`.
    func hasLocalChanges(_ installs: [ClaudeInstalledPlugins.Entry], place: CatalogPlace?) async -> Bool? {
        guard let install = installs.agreed, let revision = install.facts.revision,
              let installed = folder(of: install), let place, let path = place.path else { return nil }
        do {
            if ClaudeCatalogCopy.isGitClone(place.folder, files: reader.files) {
                return try await differs(installed, fromCommit: revision, at: path, in: place.folder)
            }
            guard let stamp = ClaudeCatalogCopy.revision(ofCatalogIn: place.folder, files: reader.files),
                  AIToolsRevision.same(stamp, revision),
                  let source = place.pluginFolder(files: reader.files) else { return nil }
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
        at path: String,
        in catalog: ClaudeProfileFiles.Folder
    ) async throws -> Bool? {
        guard let git = git() else { return nil }
        let parts = path.split(separator: "/").filter { $0 != "." }
        guard !CleanupPathText.isAbsolute(path), !parts.contains("..") else { return nil }
        let folder = parts.joined(separator: "/")
        let listing = try await answer(git, catalog, ["ls-tree", "-r", "-z", "\(revision):\(folder)"])
        let originals = try Self.originals(listing)
        let (edited, isCertain) = try Self.compare(installed, with: originals)
        guard !edited.isEmpty else { return isCertain ? false : nil }
        let rewritten = edited.filter { originals[$0] != nil }
        guard rewritten.count == edited.count else { return true }
        let prefix = folder.isEmpty ? "" : folder + "/"
        return try await areConverted(rewritten.map { prefix + $0 }, git: git, in: catalog) ? nil : true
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

    /// A file that Git converts, such as one in large file storage, differs from its commit untouched.
    private func areConverted(_ paths: [String], git: URL, in repository: ClaudeProfileFiles.Folder) async throws -> Bool {
        let output = try await answer(git, repository, ["check-attr", "-z"] + Self.convertingAttributes + ["--"] + paths)
        let fields = output.split(separator: "\0", omittingEmptySubsequences: false)
        // Three fields for each path and attribute, and the empty one after the last terminator.
        guard fields.count == paths.count * Self.convertingAttributes.count * 3 + 1 else { throw NoBasis() }
        return stride(from: 2, to: fields.count, by: 3).contains { fields[$0] != "unspecified" && fields[$0] != "unset" }
    }

    private static func originals(_ listing: String) throws -> [String: Original] {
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
    private func answer(_ git: URL, _ repository: ClaudeProfileFiles.Folder, _ command: [String]) async throws -> String {
        let options = [
            "--no-optional-locks", "--no-pager", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null",
            "-C", repository.path,
        ]
        var request = ProcessRequest(
            executableURL: git,
            arguments: options + command,
            environment: Self.environment(repository),
            inheritParentEnvironment: false,
            timeout: Self.timeLimit,
            idleTimeout: Self.timeLimit
        )
        request.standardInput = .nullDevice
        request.outputLogging = .suppressed
        request.outputDrainLimit = 2
        // A diagnostics trace would record the paths.
        let result = try await UpdateDiagnostics.$current.withValue(nil) { [request] in
            try await runner.run(request)
        }
        guard result.exitCode == 0 else { throw NoBasis() }
        return result.stdout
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
