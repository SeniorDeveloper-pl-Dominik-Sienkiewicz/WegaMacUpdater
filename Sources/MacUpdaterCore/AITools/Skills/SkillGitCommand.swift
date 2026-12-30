import Foundation

/// Runs Git so that it can ask nobody anything, runs no hook, and knows no configuration but that of
/// the repository it is pointed at. Paths, addresses and answers stay in memory.
struct SkillGitCommand: Sendable {
    /// What one command may reach beside its own repository.
    enum Reach {
        case nothing
        /// Another repository on this disk.
        case disk
        /// The source, known to Git as the remote `source`. Its address goes in the environment, not
        /// in the arguments.
        case source(address: String, transports: Set<String>)
    }

    private static let localLimit: TimeInterval = 60
    private static let transferLimit: TimeInterval = 300

    /// Keys come only from files or the Keychain: an agent of another maker may open a window.
    private static let ssh = "/usr/bin/ssh " + [
        "BatchMode=yes", "StrictHostKeyChecking=yes", "UpdateHostKeys=no", "IdentityAgent=none",
        "AddKeysToAgent=no", "ForwardAgent=no", "ClearAllForwardings=yes", "PermitLocalCommand=no",
        "ControlMaster=no", "ControlPath=none", "ConnectTimeout=20"
    ].map { "-o " + $0 }.joined(separator: " ")

    let runner: any ProcessRunning
    let git: URL

    /// Gives any exit code back; throws a block when Git gave no answer at all.
    func run(_ arguments: [String], in folder: String, reach: Reach = .nothing) async throws -> ProcessResult {
        let options = [
            "--no-pager", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "credential.helper=",
            "-c", "gc.auto=0", "-c", "maintenance.auto=false", "-c", "submodule.recurse=false", "-C", folder
        ]
        let limit = if case .source = reach { Self.transferLimit } else { Self.localLimit }
        var request = ProcessRequest(
            executableURL: git,
            arguments: options + arguments,
            environment: Self.environment(for: folder, reach: reach),
            inheritParentEnvironment: false,
            timeout: limit,
            idleTimeout: limit
        )
        request.standardInput = .nullDevice
        request.outputLogging = .suppressed
        request.outputDrainLimit = 2
        do {
            // A diagnostics trace would record the paths.
            return try await UpdateDiagnostics.$current.withValue(nil) { [request] in try await runner.run(request) }
        } catch {
            if Task.isCancelled || error is CancellationError || error as? ProcessRunnerError == .cancelled {
                throw CancellationError()
            }
            let nsError = error as NSError
            Self.log("\(arguments.first ?? "") gave no answer: \(nsError.domain), code \(nsError.code)")
            throw AIToolsChangeBlock.unreadable
        }
    }

    /// What a command that has to succeed prints.
    func answer(_ arguments: [String], in folder: String, reach: Reach = .nothing) async throws -> String {
        let result = try await run(arguments, in: folder, reach: reach)
        guard result.exitCode == 0 else { throw Self.failure(of: arguments, result) }
        return result.stdout
    }

    static func failure(of arguments: [String], _ result: ProcessResult) -> AIToolsChangeBlock {
        let block = result.stderr.split(separator: "\n").lazy.compactMap(cause).first ?? .unreadable
        log("\(arguments.first ?? "") failed with exit code \(result.exitCode): \(block)")
        return block
    }

    /// Only a message that leaves no doubt names a cause. A source that is hidden from the user and one
    /// that was removed give the same answer on GitHub, so "not found" says no more than "no access".
    private static func cause(_ line: Substring) -> AIToolsChangeBlock? {
        if line.hasPrefix("fatal: unable to access '") {
            let reason = line.components(separatedBy: "': ").last ?? ""
            if reason.hasPrefix("Could not resolve host: ") { return .offline }
            return reason == "The requested URL returned error: 403" ? .accessDenied : nil
        }
        if line.hasPrefix("ssh: Could not resolve hostname ")
            || (line.hasPrefix("ssh: connect to host ") && line.hasSuffix(": Network is unreachable")) {
            return .offline
        }
        if line.hasPrefix("fatal: could not read Username for '") || line.hasPrefix("fatal: Authentication failed for '")
            || (line.contains(": Permission denied (") && line.hasSuffix(").") && !line.hasPrefix("remote:"))
            || line == "ERROR: Repository not found."
            || (line.hasPrefix("fatal: repository '") && line.hasSuffix("' not found")) {
            return .accessDenied
        }
        if line.hasPrefix("fatal: '"), line.hasSuffix("' does not appear to be a git repository") { return .sourceGone }
        return nil
    }

    private static func environment(for folder: String, reach: Reach) -> [String: String] {
        var environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LC_ALL": "C",
            "GIT_OPTIONAL_LOCKS": "0",
            "GIT_NO_LAZY_FETCH": "1",
            "GIT_NO_REPLACE_OBJECTS": "1",
            "GIT_ALLOW_PROTOCOL": "",
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_ATTR_NOSYSTEM": "1",
            "GIT_CEILING_DIRECTORIES": URL(filePath: folder).deletingLastPathComponent().path
        ]
        switch reach {
        case .nothing: break
        case .disk: environment["GIT_ALLOW_PROTOCOL"] = "file"
        case .source(let address, let transports):
            environment["GIT_ALLOW_PROTOCOL"] = transports.sorted().joined(separator: ":")
            environment["GIT_SSH_COMMAND"] = ssh
            environment["SSH_ASKPASS_REQUIRE"] = "never"
            environment["GIT_CONFIG_COUNT"] = "1"
            environment["GIT_CONFIG_KEY_0"] = "remote.source.url"
            environment["GIT_CONFIG_VALUE_0"] = address
        }
        return environment
    }

    private static func log(_ what: String) {
        WegaLog.info(.process, "AI tools, a skill's Git clone: \(what)")
    }
}
