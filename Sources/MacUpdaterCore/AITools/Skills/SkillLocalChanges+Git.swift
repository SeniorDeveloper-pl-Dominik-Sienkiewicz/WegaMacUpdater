import Foundation

/// Reads the last commit of a user's own working copy. Git is asked only for what it can answer from
/// its objects and attributes: `status` and `diff` would run the filters the repository names.
extension AIToolsSkillLocalChanges {
    private struct Committed {
        let mode: FileMode
        let hash: String
    }

    private static let timeLimit: TimeInterval = 20
    private static let convertingAttributes = ["filter", "ident", "working-tree-encoding"]

    func gitChanges(in folder: String, repository: String) async throws -> [AIToolsSkillFileChange] {
        guard let git else { throw AIToolsSkillNoBasis.noGit }
        let prefix: String
        if folder == repository {
            prefix = ""
        } else {
            guard folder.utf8.starts(with: (repository + "/").utf8) else { throw AIToolsSkillNoBasis.gitFailed }
            prefix = String(folder.dropFirst(repository.count + 1)) + "/"
        }

        let tree = "HEAD:" + prefix.dropLast()
        let committed = try Self.committed(await answer(git, repository, ["ls-tree", "-r", "-z", tree]))
        guard !committed.isEmpty else { throw AIToolsSkillNoBasis.notCommitted }

        let onDisk = Dictionary(
            try Self.snapshot(of: folder).files.map { ($0.path, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var changes = committed.keys.filter { onDisk[$0] == nil }.map { AIToolsSkillFileChange(path: $0, kind: .removed) }
        var rewritten: [String] = []
        for (path, file) in onDisk {
            guard let known = committed[path] else {
                if !Self.isFinderFile(path) { changes.append(.init(path: path, kind: .added)) }
                continue
            }
            let sameContent = Self.hex(Self.blobHash(file.content)) == known.hash
            if sameContent, file.mode == known.mode { continue }
            if !sameContent {
                guard Self.hex(Self.blobHash(Self.withUnixLineEndings(file.content))) != known.hash else {
                    throw AIToolsSkillNoBasis.converted
                }
                rewritten.append(prefix + path)
            }
            changes.append(.init(path: path, kind: .changed))
        }
        if !rewritten.isEmpty {
            try await requireUnconverted(rewritten, git: git, repository: repository)
        }
        return changes.sorted { $0.path < $1.path }
    }

    /// A file that git converts, such as one in large file storage, differs from its commit untouched.
    private func requireUnconverted(_ paths: [String], git: URL, repository: String) async throws {
        let arguments = ["check-attr", "-z"] + Self.convertingAttributes + ["--"] + paths
        let fields = try await answer(git, repository, arguments).split(separator: "\0", omittingEmptySubsequences: false)
        // Three fields for each path and attribute, and the empty one after the last terminator.
        guard fields.count == paths.count * Self.convertingAttributes.count * 3 + 1 else {
            throw AIToolsSkillNoBasis.gitFailed
        }
        let values = stride(from: 2, to: fields.count, by: 3).map { fields[$0] }
        guard values.allSatisfy({ $0 == "unspecified" || $0 == "unset" }) else { throw AIToolsSkillNoBasis.converted }
    }

    private static func committed(_ listing: String) throws(AIToolsSkillNoBasis) -> [String: Committed] {
        guard listing.isEmpty || listing.hasSuffix("\0") else { throw .gitFailed }
        var result: [String: Committed] = [:]
        for record in listing.split(separator: "\0") {
            let halves = record.split(separator: "\t", maxSplits: 1)
            let fields = halves.first?.split(separator: " ") ?? []
            guard halves.count == 2, fields.count == 3 else { throw .gitFailed }
            // A submodule, a repository with SHA-256 objects, or a name that is not text.
            guard fields[1] == "blob", fields[2].count == 40, !halves[1].contains("\u{FFFD}") else {
                throw .unsupportedContent
            }
            let mode = FileMode(rawValue: String(fields[0])) ?? .file
            result[String(halves[1])] = Committed(mode: mode, hash: String(fields[2]))
        }
        return result
    }

    private func answer(_ git: URL, _ repository: String, _ command: [String]) async throws -> String {
        let options = [
            "--no-optional-locks", "--no-pager",
            "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null",
            "-C", repository
        ]
        var request = ProcessRequest(
            executableURL: git,
            arguments: options + command,
            environment: Self.environment(repository: repository),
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
        guard result.exitCode == 0 else { throw AIToolsSkillNoBasis.gitFailed }
        return result.stdout
    }

    /// Nothing of Wega's own environment and no configuration but the repository's. No protocol is
    /// allowed, so a partial clone cannot fetch a missing object.
    private static func environment(repository: String) -> [String: String] {
        [
            "PATH": "/usr/bin:/bin",
            "GIT_OPTIONAL_LOCKS": "0",
            "GIT_NO_LAZY_FETCH": "1",
            "GIT_NO_REPLACE_OBJECTS": "1",
            "GIT_ALLOW_PROTOCOL": "",
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CEILING_DIRECTORIES": URL(filePath: repository).deletingLastPathComponent().path
        ]
    }
}
