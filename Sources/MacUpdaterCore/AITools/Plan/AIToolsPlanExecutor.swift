import Foundation
import Synchronization

/// How a request to run one plan ended.
public enum AIToolsExecutionEnd: Equatable, Sendable {
    /// The command was not run and nothing was recorded.
    case notStarted(AIToolsExecutionBlock)
    /// The start was recorded. The outcome says what is installed, `command` how the command ended.
    case ended(AIToolsOperationOutcome, command: AIToolsCommandEnd)
}

public enum AIToolsExecutionBlock: Equatable, Sendable {
    case stopped
    /// Another run for the same install has not ended yet.
    case alreadyRunning
    case noCommand
    /// The fresh read failed, so the plan could not be compared with anything.
    case stateUnreadable
    case changed([AIToolsPlanDifference])
    case needsHookConsent
    case refused(AIToolsRefusal)
    case startNotSaved
}

public enum AIToolsCommandEnd: CaseIterable, Equatable, Sendable {
    case done
    case failed
    case unexpectedAnswer
    case tooLong
    case stopped
    case couldNotStart
}

/// Runs one planned update with Claude Code's own command. What the command prints is decoded into
/// no type but its short outcome word, and reaches no result and no log line.
///
/// One executor lets one write at a time through for an install, so the app keeps a single one.
public final class AIToolsPlanExecutor: Sendable {
    public struct Dependencies: Sendable {
        public let runner: any ProcessRunning
        public let home: URL
        public let locateCommand: @Sendable () -> URL?
        public let environment: [String: String]
        public let readPlan: @Sendable (AIToolsPluginIdentity) async throws -> AIToolsOperationPlan?
        public let readInstalled: @Sendable (AIToolsPluginIdentity) async throws -> AIToolsInstalledFacts?
        public let admission: any AIToolsAdmitting
        public let journal: any AIToolsOperationJournaling
        public let now: @Sendable () -> Date

        /// `environment` is Wega's own; only the variables the command needs are taken from it.
        /// `readPlan` gives no plan once the plugin is up to date, so what is installed after the
        /// command comes from `readInstalled`; `nil` there means that it could not be told.
        public init(
            runner: any ProcessRunning,
            home: URL,
            locateCommand: @escaping @Sendable () -> URL?,
            environment: [String: String],
            readPlan: @escaping @Sendable (AIToolsPluginIdentity) async throws -> AIToolsOperationPlan?,
            readInstalled: @escaping @Sendable (AIToolsPluginIdentity) async throws -> AIToolsInstalledFacts?,
            admission: any AIToolsAdmitting,
            journal: any AIToolsOperationJournaling,
            now: @escaping @Sendable () -> Date = { Date() }
        ) {
            self.runner = runner
            self.home = home
            self.locateCommand = locateCommand
            self.environment = environment
            self.readPlan = readPlan
            self.readInstalled = readInstalled
            self.admission = admission
            self.journal = journal
            self.now = now
        }
    }

    /// The command prints nothing until it ends, so both time limits are the same.
    private static let timeLimit: TimeInterval = 110

    private struct Answer: Decodable {
        let outcome: String
    }

    private let dependencies: Dependencies
    private let running = Mutex<Set<AIToolsPluginIdentity>>([])

    public init(_ dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    /// `hookConsent` counts only for this very plan. Cancelling stops the command; what is installed
    /// is then still read and recorded.
    public func run(_ plan: AIToolsOperationPlan, hookConsent: AIToolsHookConsent? = nil) async -> AIToolsExecutionEnd {
        guard running.withLock({ $0.insert(plan.identity).inserted }) else { return .notStarted(.alreadyRunning) }
        defer { running.withLock { _ = $0.remove(plan.identity) } }

        // A diagnostics trace would record the arguments and the answer.
        return await UpdateDiagnostics.$current.withValue(nil) {
            let end = await execute(plan, hookConsent: hookConsent)
            if case .notStarted(let block) = end {
                WegaLog.info(.process, "Claude Code plugin update not started: \(block)")
            }
            return end
        }
    }

    static func logLine(for outcome: AIToolsOperationOutcome, command: AIToolsCommandEnd) -> String {
        "Claude Code plugin update: \(outcome.rawValue), command \(command)"
    }

    private func execute(_ plan: AIToolsOperationPlan, hookConsent: AIToolsHookConsent?) async -> AIToolsExecutionEnd {
        if let block = await block(of: plan, hookConsent: hookConsent) { return .notStarted(block) }
        guard let command = dependencies.locateCommand() else { return .notStarted(.noCommand) }

        let operation: UUID
        do {
            operation = try await dependencies.journal.start(plan, at: dependencies.now())
        } catch {
            if Task.isCancelled || error is CancellationError { return .notStarted(.stopped) }
            Self.logFailure("start could not be saved", error)
            return .notStarted(.startNotSaved)
        }

        let commandEnd = await run(command, for: plan, operation: operation)
        // A cancelled task could neither read nor record what the command left behind.
        return await Task { await settle(plan, operation: operation, command: commandEnd) }.value
    }

    // MARK: - Before the command

    private func block(of plan: AIToolsOperationPlan, hookConsent: AIToolsHookConsent?) async -> AIToolsExecutionBlock? {
        let fresh: AIToolsOperationPlan?
        do {
            fresh = try await dependencies.readPlan(plan.identity)
        } catch {
            if Task.isCancelled || error is CancellationError { return .stopped }
            Self.logFailure("fresh read failed", error)
            return .stateUnreadable
        }
        guard !Task.isCancelled else { return .stopped }
        let differences = plan.differences(from: fresh)
        guard differences.isEmpty else { return .changed(differences) }

        let admission = await dependencies.admission.admission(of: plan, hookConsent: hookConsent)
        guard !Task.isCancelled else { return .stopped }
        return switch admission {
        case .admitted: Self.argumentRefusal(of: plan.identity).map { .refused($0) }
        case .needsHookConsent: .needsHookConsent
        case .refused(let refusal): .refused(refusal)
        }
    }

    /// What must never reach the command's arguments, whatever the admission said.
    private static func argumentRefusal(of identity: AIToolsPluginIdentity) -> AIToolsRefusal? {
        switch identity.scope {
        case .user: break
        case .managed: return .managedScope
        case .project, .local, .other: return .otherScope
        }
        let areAccepted = [identity.name, identity.catalog].allSatisfy(AIToolsCatalogName.isAccepted)
        return areAccepted ? nil : .nameNotAccepted
    }

    // MARK: - The command

    private func run(_ command: URL, for plan: AIToolsOperationPlan, operation: UUID) async -> AIToolsCommandEnd {
        guard !Task.isCancelled else { return .stopped }
        do {
            let result = try await dependencies.runner.run(request(command, for: plan))
            return Task.isCancelled ? .stopped : Self.commandEnd(of: result)
        } catch {
            if Task.isCancelled || error is CancellationError { return .stopped }
            switch error as? ProcessRunnerError {
            case .cancelled: return .stopped
            case .timedOut, .idleTimedOut: return .tooLong
            case nil:
                Self.logFailure("command could not be started", error, operation: operation)
                return .couldNotStart
            }
        }
    }

    private func request(_ command: URL, for plan: AIToolsOperationPlan) -> ProcessRequest {
        let arguments = switch plan.method {
        case .claudeCode: ["plugin", "update", plan.identity.claudeKey, "--scope", "user", "--json"]
        }
        var request = ProcessRequest(
            executableURL: command,
            arguments: arguments,
            environment: commandEnvironment(command),
            inheritParentEnvironment: false,
            timeout: Self.timeLimit,
            idleTimeout: Self.timeLimit
        )
        request.standardInput = .nullDevice
        request.outputLogging = .suppressed
        // A helper the command leaves behind must not keep the update running.
        request.outputDrainLimit = 2
        return request
    }

    private func commandEnvironment(_ command: URL) -> [String: String] {
        let passed = ["USER", "LOGNAME", "TMPDIR", "LANG", "SSH_AUTH_SOCK"]
        var result = dependencies.environment.filter { passed.contains($0.key) }
        result["HOME"] = dependencies.home.path
        result["PATH"] = "\(command.deletingLastPathComponent().path):\(SystemPaths.homebrewProcessPath)"
        result["GIT_TERMINAL_PROMPT"] = "0"
        result["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        result["DISABLE_TELEMETRY"] = "1"
        result["DISABLE_ERROR_REPORTING"] = "1"
        result["DISABLE_AUTOUPDATER"] = "1"
        return result
    }

    private static func commandEnd(of result: ProcessResult) -> AIToolsCommandEnd {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(result.stdout.utf8)),
              (answer.outcome == "ok") == (result.exitCode == 0)
        else { return .unexpectedAnswer }
        return answer.outcome == "ok" ? .done : .failed
    }

    // MARK: - After the command

    private func settle(
        _ plan: AIToolsOperationPlan, operation: UUID, command: AIToolsCommandEnd
    ) async -> AIToolsExecutionEnd {
        let outcome = await outcome(of: plan, operation: operation, command: command)
        WegaLog.log(.info, .process, Self.logLine(for: outcome, command: command), operationID: operation)
        do {
            try await dependencies.journal.finish(operation, as: outcome, at: dependencies.now())
        } catch {
            Self.logFailure("outcome could not be saved", error, operation: operation)
        }
        return .ended(outcome, command: command)
    }

    private func outcome(
        of plan: AIToolsOperationPlan, operation: UUID, command: AIToolsCommandEnd
    ) async -> AIToolsOperationOutcome {
        guard command != .couldNotStart else { return .failed }
        do {
            guard let installed = try await dependencies.readInstalled(plan.identity) else { return .unconfirmed }
            return Self.outcome(of: plan, installed: installed, command: command)
        } catch {
            Self.logFailure("read after the command failed", error, operation: operation)
            return .unconfirmed
        }
    }

    private static func outcome(
        of plan: AIToolsOperationPlan, installed: AIToolsInstalledFacts, command: AIToolsCommandEnd
    ) -> AIToolsOperationOutcome {
        guard installed.version != nil || installed.revision != nil else { return .unconfirmed }
        if isSame(installed, plan.installed) { return command == .failed ? .failed : .unchanged }
        let isCandidate: Bool? = switch plan.candidate {
        case .version(let version): installed.version.map { $0 == version }
        case .revision(let revision): installed.revision.map { AIToolsRevision.same($0, revision) }
        }
        guard let isCandidate else { return .unconfirmed }
        return isCandidate ? .updated : .otherTarget
    }

    private static func isSame(_ a: AIToolsInstalledFacts, _ b: AIToolsInstalledFacts) -> Bool {
        guard a.version == b.version else { return false }
        guard let first = a.revision, let second = b.revision else { return a.revision == b.revision }
        return AIToolsRevision.same(first, second)
    }

    /// The kind of error is its domain and code; its text can hold a path.
    private static func logFailure(_ what: String, _ error: any Error, operation: UUID? = nil) {
        let nsError = error as NSError
        WegaLog.log(
            .warning, .process, "Claude Code plugin update: \(what): \(nsError.domain), code \(nsError.code)",
            operationID: operation
        )
    }
}
