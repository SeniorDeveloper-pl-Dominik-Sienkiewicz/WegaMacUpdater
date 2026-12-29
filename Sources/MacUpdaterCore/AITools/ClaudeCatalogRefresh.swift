import Foundation

/// Refreshes one catalog with Claude Code's own command. The answer's free text and the error
/// output are decoded into no type and reach no outcome and no log line.
public struct ClaudeCatalogRefresh: AIToolsRefreshing {
    /// The command prints nothing until it ends, so both time limits are the same.
    private static let timeLimit: TimeInterval = 110

    private struct Answer: Decodable {
        let outcome: String
        let failureCode: String?
    }

    private let runner: any ProcessRunning
    private let home: URL
    private let locateCommand: @Sendable () -> URL?
    private let knownCatalogs: @Sendable () async -> [AIToolsKnownCatalog]
    private let environment: [String: String]

    /// `environment` is Wega's own; only the variables the command needs are taken from it.
    public init(
        runner: any ProcessRunning,
        home: URL,
        locateCommand: @escaping @Sendable () -> URL?,
        knownCatalogs: @escaping @Sendable () async -> [AIToolsKnownCatalog],
        environment: [String: String]
    ) {
        self.runner = runner
        self.home = home
        self.locateCommand = locateCommand
        self.knownCatalogs = knownCatalogs
        self.environment = environment
    }

    public func refresh(catalog: String) async -> AIToolsRefreshEnd {
        // A diagnostics trace would record the arguments and the answer.
        await UpdateDiagnostics.$current.withValue(nil) {
            do {
                let end = try await start(catalog)
                if case .ended(let outcome) = end {
                    WegaLog.info(.process, Self.logLine(for: outcome))
                }
                return end
            } catch {
                WegaLog.info(.process, Self.launchFailureLine(for: error))
                return .ended(.noCommand)
            }
        }
    }

    static func logLine(for outcome: AIToolsRefreshOutcome) -> String {
        let text = switch outcome {
        case .done: "done"
        case .stopped: "stopped"
        case .tooLong: "too long"
        case .noCommand: "no command"
        case .unexpectedAnswer: "unexpected answer"
        case .unknownCatalog: "unknown catalog"
        case .unreachable: "source unreachable"
        }
        return "Claude Code catalog refresh: \(text)"
    }

    /// The kind of error is its domain and code; its text can hold a path.
    private static func launchFailureLine(for error: any Error) -> String {
        let nsError = error as NSError
        return "Claude Code catalog refresh: command could not be started: \(nsError.domain), code \(nsError.code)"
    }

    /// Throws only the error of a command that was found and could not be started.
    private func start(_ catalog: String) async throws -> AIToolsRefreshEnd {
        let catalogs = await knownCatalogs()
        // A read that was cancelled may list nothing, which is not an unknown catalog.
        guard !Task.isCancelled else { return .ended(.stopped) }

        guard let command = locateCommand() else { return .ended(.noCommand) }
        guard let known = catalogs.first(where: { $0.name == catalog }) else { return .ended(.unknownCatalog) }
        guard AIToolsCatalogName.isAccepted(catalog), known.refreshBlock == nil else { return .notStarted }

        return .ended(try await run(command, catalog: catalog))
    }

    private func run(_ command: URL, catalog: String) async throws -> AIToolsRefreshOutcome {
        do {
            let result = try await runner.run(request(command, catalog: catalog))
            return Task.isCancelled ? .stopped : Self.outcome(of: result)
        } catch {
            if Task.isCancelled || error is CancellationError { return .stopped }
            switch error as? ProcessRunnerError {
            case .cancelled: return .stopped
            case .timedOut, .idleTimedOut: return .tooLong
            case nil: throw error
            }
        }
    }

    private func request(_ command: URL, catalog: String) -> ProcessRequest {
        var request = ProcessRequest(
            executableURL: command,
            arguments: ["plugin", "marketplace", "update", catalog, "--json"],
            environment: commandEnvironment(command),
            inheritParentEnvironment: false,
            timeout: Self.timeLimit,
            idleTimeout: Self.timeLimit
        )
        request.standardInput = .nullDevice
        request.outputLogging = .suppressed
        // A helper the command leaves behind must not keep the refresh running.
        request.outputDrainLimit = 2
        return request
    }

    private func commandEnvironment(_ command: URL) -> [String: String] {
        let passed = ["USER", "LOGNAME", "TMPDIR", "LANG", "SSH_AUTH_SOCK"]
        var result = environment.filter { passed.contains($0.key) }
        result["HOME"] = home.path
        result["PATH"] = "\(command.deletingLastPathComponent().path):\(SystemPaths.homebrewProcessPath)"
        result["GIT_TERMINAL_PROMPT"] = "0"
        result["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        result["DISABLE_TELEMETRY"] = "1"
        result["DISABLE_ERROR_REPORTING"] = "1"
        result["DISABLE_AUTOUPDATER"] = "1"
        return result
    }

    private static func outcome(of result: ProcessResult) -> AIToolsRefreshOutcome {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(result.stdout.utf8)),
              (answer.outcome == "ok") == (result.exitCode == 0)
        else { return .unexpectedAnswer }
        if answer.outcome == "ok" { return .done }
        return answer.failureCode == "not_configured" ? .unknownCatalog : .unreachable
    }
}
