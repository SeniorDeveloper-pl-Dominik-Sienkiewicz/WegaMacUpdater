import Foundation

/// Refreshes one catalog with Claude Code's own command.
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
        await start(catalog)
    }

    private func start(_ catalog: String) async -> AIToolsRefreshEnd {
        let catalogs = await knownCatalogs()
        // A read that was cancelled may list nothing, which is not an unknown catalog.
        guard !Task.isCancelled else { return .ended(.stopped) }

        guard let command = locateCommand() else { return .ended(.noCommand) }
        guard let known = catalogs.first(where: { $0.name == catalog }) else { return .ended(.unknownCatalog) }
        guard AIToolsCatalogName.isAccepted(catalog), known.refreshBlock == nil else { return .notStarted }

        return .ended(await run(command, catalog: catalog))
    }

    private func run(_ command: URL, catalog: String) async -> AIToolsRefreshOutcome {
        do {
            let result = try await runner.run(request(command, catalog: catalog))
            return Task.isCancelled ? .stopped : Self.outcome(of: result)
        } catch {
            if Task.isCancelled || error is CancellationError { return .stopped }
            return switch error as? ProcessRunnerError {
            case .cancelled: .stopped
            case .timedOut, .idleTimedOut: .tooLong
            case nil: .noCommand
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
