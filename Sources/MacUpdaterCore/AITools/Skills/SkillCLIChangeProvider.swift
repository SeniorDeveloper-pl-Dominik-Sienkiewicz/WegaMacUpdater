import Foundation

/// Updates one skill of the shared folder with the Skills CLI that installed it. A project's skill is
/// never named to the CLI: it always gets the user's own scope, one name and a neutral folder.
public struct SkillCLIChangeProvider: AIToolsChangeProviding {
    public struct Dependencies: Sendable {
        let runner: any ProcessRunning
        let home: URL
        let environment: [String: String]
        let searchPath: @Sendable () async -> [String]?
        let knownFolders: [String]
        let hasGit: @Sendable () -> Bool

        /// `environment` is Wega's own; only the variables the command needs are taken from it.
        /// `searchPath` is the login shell's `PATH`, or `nil` when it was not read. Without
        /// `knownFolders` the places installers use are looked at besides it.
        public init(
            runner: any ProcessRunning, home: URL, environment: [String: String],
            searchPath: @escaping @Sendable () async -> [String]?, knownFolders: [URL]? = nil,
            hasGit: @escaping @Sendable () -> Bool = { CommandLineToolsChecker.status() == .installed }
        ) {
            self.runner = runner
            self.home = home
            self.environment = environment
            self.searchPath = searchPath
            self.knownFolders = (knownFolders ?? BinaryLocator.claudeCandidates(home: home).map { $0.deletingLastPathComponent() })
                .map(\.path)
            self.hasGit = hasGit
        }
    }

    private static let nodeTimeLimit: TimeInterval = 20
    private static let checkTimeLimit: TimeInterval = 180
    /// The CLI deletes the old folder and copies the new one file by file, so stopping it breaks the
    /// skill. This limit only keeps a hung command from staying for ever.
    private static let updateTimeLimit: TimeInterval = 30 * 60

    private let dependencies: Dependencies
    private let environment: SkillCLIEnvironment
    private let reader: SkillCLIReader

    public init(_ dependencies: Dependencies) {
        self.dependencies = dependencies
        environment = SkillCLIEnvironment(own: dependencies.environment)
        reader = SkillCLIReader(home: dependencies.home, environment: environment)
    }

    /// Whether the CLI's record names the skill, so that this provider and not the one of a Git copy
    /// answers for it. A record that cannot be read may name it, so it counts.
    public func isRecorded(_ item: AIToolsItem) -> Bool {
        guard let name = Self.name(of: item) else { return false }
        return switch reader.lock() {
        case .missing: false
        case .unreadable: true
        case .read(let lock, _): !lock.entries(forFolder: name).isEmpty
        }
    }

    // MARK: - Before the change

    public func finding(for target: AIToolsChangeTarget) async throws -> AIToolsChangeFinding {
        guard case .update(let item) = target, let name = Self.name(of: item) else { return .blocked(.notSupported) }
        do {
            let install = try reader.install(of: name)
            let evidence = try reader.surroundings(of: name, install)
            guard !reader.isRecordInUse(install) else { return .blocked(.unreadable) }
            let command = try await command()
            guard let latest = try await latestHash(of: name, install, command) else { return .nothingToUpdate }
            return .ready(AIToolsChangePlan(
                target: target, item: item, method: .skillsCLI,
                installed: AIToolsChangeState(revision: install.revision),
                candidate: AIToolsChangeState(revision: latest), consents: [.uncheckedContent],
                recovery: AIToolsRecoveryMaterial(folder: install.folder, lockFile: install.lockFile, lockKey: name),
                evidence: evidence
            ))
        } catch let block as AIToolsChangeBlock {
            return .blocked(block)
        }
    }

    /// `nil` when the source holds what is installed.
    private func latestHash(
        of name: String, _ install: SkillCLIReader.Install, _ command: SkillCLICommand
    ) async throws -> String? {
        let result = try await answer(command, ["check", name, "-g", "--json"], timeLimit: Self.checkTimeLimit)
        guard let answer = SkillCLIAnswer(result.stdout, about: name) else { throw AIToolsChangeBlock.unreadable }
        switch answer.status {
        case "up_to_date" where answer.hash == install.revision:
            return nil
        case "outdated":
            guard answer.hash == install.revision, let latest = answer.latestHash, latest != install.revision,
                  latest.count == install.revision.count, AIToolsChangeState(revision: latest).revision == latest
            else { throw AIToolsChangeBlock.unreadable }
            return latest
        case "missing":
            throw AIToolsChangeBlock.itemMissing
        case "modified":
            throw AIToolsChangeBlock.localChanges
        case "skipped":
            throw answer.reason == "Deleted upstream" ? AIToolsChangeBlock.sourceGone : .notSupported
        default:
            // The CLI says the same without a network and for a source that is gone.
            throw AIToolsChangeBlock.unreadable
        }
    }

    private func command() async throws -> SkillCLICommand {
        let onPath = (await dependencies.searchPath() ?? []).filter(CleanupPathText.isAbsolute)
        try Task.checkCancellation()
        let disk = GuardedCleanupFileSystem(
            base: LiveCleanupFileSystem(),
            guard: ProtectedLocationGuard(home: dependencies.home, mounts: LiveMountTable())
        )
        let command = try SkillCLICommand.locate(in: onPath + dependencies.knownFolders, fileSystem: disk)
        // Without Apple's tools the system's own `git` opens an install dialog.
        guard dependencies.hasGit() else { throw AIToolsChangeBlock.toolMissing }
        let node = try await answer(command, nil, timeLimit: Self.nodeTimeLimit)
        guard node.exitCode == 0, SkillCLICommand.isNodeSupported(node.stdout) else {
            throw AIToolsChangeBlock.toolVersionUnchecked
        }
        return command
    }

    /// A command that only reads. One that gives no answer leaves the state unknown.
    private func answer(
        _ command: SkillCLICommand, _ arguments: [String]?, timeLimit: TimeInterval
    ) async throws -> ProcessResult {
        do {
            let result = try await run(command, arguments, timeLimit: timeLimit)
            try Task.checkCancellation()
            return result
        } catch {
            if Self.isCancellation(error) { throw CancellationError() }
            Self.logFailure("read gave no answer", error)
            throw AIToolsChangeBlock.unreadable
        }
    }

    // MARK: - The change

    public func perform(
        _ plan: AIToolsChangePlan, operation: UUID, progress: @escaping @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd {
        guard case .update(plan.item) = plan.target, plan.method == .skillsCLI, let name = Self.name(of: plan.item) else {
            return .couldNotStart
        }
        do {
            let command = try await command()
            // The private copy took its time, and an edit made meanwhile is in no copy.
            let install = try reader.install(of: name)
            guard install.revision == plan.installed.revision, !reader.isRecordInUse(install),
                  try reader.surroundings(of: name, install) == plan.evidence else { return .couldNotStart }
            guard !Task.isCancelled else { return .stopped }
            return await update(name, command, operation: operation)
        } catch {
            if Self.isCancellation(error) { return .stopped }
            Self.logFailure("command could not be started", error, operation: operation)
            return .couldNotStart
        }
    }

    /// Runs in a task of its own: the CLI deletes the old folder before it copies the new one, so a
    /// stop in between would leave no skill.
    private func update(_ name: String, _ command: SkillCLICommand, operation: UUID) async -> AIToolsChangeCommandEnd {
        do {
            let result = try await Task {
                try await run(command, ["update", name, "-g", "-y", "--json"], timeLimit: Self.updateTimeLimit)
            }.value
            return Self.end(of: result, name: name)
        } catch ProcessRunnerError.cancelled {
            return .stopped
        } catch is ProcessRunnerError {
            return .tooLong
        } catch {
            Self.logFailure("command could not be started", error, operation: operation)
            return .couldNotStart
        }
    }

    private static func end(of result: ProcessResult, name: String) -> AIToolsChangeCommandEnd {
        guard let answer = SkillCLIAnswer(result.stdout, about: name) else { return .unexpectedAnswer }
        return switch (answer.status, result.exitCode) {
        case ("updated", 0), ("up_to_date", 0): .done
        case ("failed", _), ("skipped", _): .failed
        default: .unexpectedAnswer
        }
    }

    /// Without `arguments` it only asks Node.js for its version.
    private func run(
        _ command: SkillCLICommand, _ arguments: [String]?, timeLimit: TimeInterval
    ) async throws -> ProcessResult {
        let variables = environment.variables(node: command.node, home: dependencies.home)
        var request = ProcessRequest(
            executableURL: command.node,
            arguments: arguments.map { [command.entry.path] + $0 } ?? ["--version"],
            environment: variables,
            inheritParentEnvironment: false,
            timeout: timeLimit,
            idleTimeout: timeLimit
        )
        request.standardInput = .nullDevice
        request.outputLogging = .suppressed
        request.outputDrainLimit = 2
        // A diagnostics trace would record the arguments and the answer.
        return try await UpdateDiagnostics.$current.withValue(nil) { [request] in
            try await dependencies.runner.run(request)
        }
    }

    // MARK: - After the change

    public func state(after plan: AIToolsChangePlan) async throws -> AIToolsChangeState? {
        guard let name = Self.name(of: plan.item), let install = try? reader.install(of: name),
              let surroundings = try? reader.surroundings(of: name, install), surroundings == plan.evidence
        else { return nil }
        return AIToolsChangeState(revision: install.revision)
    }

    public func state(of item: AIToolsItem) async throws -> AIToolsChangeState? {
        guard let name = Self.name(of: item), let install = try? reader.install(of: name) else { return nil }
        return AIToolsChangeState(revision: install.revision)
    }

    // MARK: - Private

    /// `nil` for a skill outside the shared folder and for a name that may not reach a command.
    private static func name(of item: AIToolsItem) -> String? {
        guard case .skill(let name, agent: nil) = item, AIToolsCatalogName.isAccepted(name) else { return nil }
        return name
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        Task.isCancelled || error is CancellationError || error as? ProcessRunnerError == .cancelled
    }

    /// The kind of error is its domain and code; its text can hold a path.
    private static func logFailure(_ what: String, _ error: any Error, operation: UUID? = nil) {
        let nsError = error as NSError
        WegaLog.log(.warning, .process, "Skills CLI: \(what): \(nsError.domain), code \(nsError.code)", operationID: operation)
    }
}
