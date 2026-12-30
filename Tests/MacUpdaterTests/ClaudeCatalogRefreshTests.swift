import Foundation
import Synchronization
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

/// Serialized, because one test reads the lines the refresh logs, and they are alike in every test.
@Suite("Refreshing one Claude Code catalog", .serialized)
struct ClaudeCatalogRefreshTests {
    private static let command = URL(filePath: "/opt/sample/bin/claude")
    private static let ok = #"{"command":"marketplace-update","outcome":"ok","marketplace":"sample-tools"}"#

    @Test func startsTheUpdateCommandForTheNamedCatalogWithAClosedEnvironment() async throws {
        let runner = FakeRefreshRunner(answering: Self.ok)
        let inherited = [
            "USER": "sample", "LOGNAME": "sample", "TMPDIR": "/private/sample-tmp", "LANG": "pl_PL.UTF-8",
            "HOME": "/elsewhere", "PATH": "/elsewhere/bin", "ANTHROPIC_API_KEY": "not-passed", "SHELL": "/bin/zsh",
        ]

        _ = await refresh(runner, environment: inherited).refresh(catalog: "sample-tools")

        let request = try #require(runner.requests.first)
        #expect(runner.requests.count == 1)
        #expect(request.executableURL == Self.command)
        #expect(request.arguments == ["plugin", "marketplace", "update", "sample-tools", "--json"])
        #expect(request.environment == [
            "HOME": "/sample/home", "USER": "sample", "LOGNAME": "sample", "TMPDIR": "/private/sample-tmp",
            "LANG": "pl_PL.UTF-8", "PATH": "/opt/sample/bin:" + SystemPaths.homebrewProcessPath,
            "GIT_TERMINAL_PROMPT": "0", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "DISABLE_TELEMETRY": "1",
            "DISABLE_ERROR_REPORTING": "1", "DISABLE_AUTOUPDATER": "1",
        ])
        #expect(!request.inheritParentEnvironment)
        #expect(request.standardInput == .nullDevice)
        #expect(request.timeout == 110)
        #expect(request.idleTimeout == 110)
        #expect(request.outputDrainLimit == 2)
    }

    @Test func searchPathStartsAtTheCommandAndTheAgentSocketIsPassedOnlyWhenPresent() async throws {
        let without = FakeRefreshRunner(answering: Self.ok)
        let with = FakeRefreshRunner(answering: Self.ok)

        _ = await refresh(without, environment: [:]).refresh(catalog: "sample-tools")
        _ = await refresh(with, environment: ["SSH_AUTH_SOCK": "/private/agent.sock"]).refresh(catalog: "sample-tools")

        let bare = try #require(without.requests.first).environment
        let socketed = try #require(with.requests.first).environment
        #expect(bare["PATH"]?.hasPrefix("/opt/sample/bin:") == true)
        #expect(bare["SSH_AUTH_SOCK"] == nil)
        #expect(bare["USER"] == nil)
        #expect(socketed["SSH_AUTH_SOCK"] == "/private/agent.sock")
    }

    @Test func refusedNameOrFolderCatalogStartsNothing() async {
        let names = ["", "-sample", "sample tools", "sample;tools", "desk-folder"]
        let listed = names.map {
            AIToolsKnownCatalog(name: $0, refreshBlock: $0 == "desk-folder" ? .folderOnThisMac : nil)
        }

        for name in names {
            let runner = FakeRefreshRunner(answering: Self.ok)
            let end = await refresh(runner, catalogs: listed).refresh(catalog: name)

            #expect(end == .notStarted, "\(name)")
            #expect(runner.requests.isEmpty, "\(name)")
        }
    }

    @Test func unknownCatalogOrMissingCommandEndsWithItsReasonAndStartsNothing() async {
        let runner = FakeRefreshRunner(answering: Self.ok)

        let unknown = await refresh(runner).refresh(catalog: "gone-tools")
        let noCommand = await refresh(runner, command: nil).refresh(catalog: "sample-tools")
        let neither = await refresh(runner, command: nil).refresh(catalog: "gone-tools")

        #expect(unknown == .ended(.unknownCatalog))
        #expect(noCommand == .ended(.noCommand))
        #expect(neither == .ended(.noCommand), "the command is checked first")
        #expect(runner.requests.isEmpty)
    }

    @Test func theFirstFittingRowOfTheTableDecidesTheOutcome() async throws {
        let notConfigured = try sample("claude-refresh-not-configured")
        let unreachable = try sample("claude-refresh-unreachable")
        let ok = try sample("claude-refresh-ok")
        let rows = [
            Row("total limit", FakeRefreshRunner(throwing: ProcessRunnerError.timedOut(seconds: 110)), .tooLong),
            Row("silence limit", FakeRefreshRunner(throwing: ProcessRunnerError.idleTimedOut(seconds: 110)), .tooLong),
            Row("cannot start", FakeRefreshRunner(throwing: CocoaError(.fileNoSuchFile)), .noCommand),
            Row("no answer", FakeRefreshRunner(answering: "", exitCode: 1), .unexpectedAnswer),
            Row("plain text", FakeRefreshRunner(answering: "error: unknown option"), .unexpectedAnswer),
            Row("no outcome", FakeRefreshRunner(answering: #"{"failureCode":"not_configured"}"#, exitCode: 1), .unexpectedAnswer),
            Row("ok, exit 1", FakeRefreshRunner(answering: ok, exitCode: 1), .unexpectedAnswer),
            Row("failed, exit 0", FakeRefreshRunner(answering: unreachable), .unexpectedAnswer),
            Row("not configured, exit 0", FakeRefreshRunner(answering: notConfigured), .unexpectedAnswer),
            Row("ok", FakeRefreshRunner(answering: ok), .done),
            Row("not configured", FakeRefreshRunner(answering: notConfigured, exitCode: 1), .unknownCatalog),
            Row("unreachable", FakeRefreshRunner(answering: unreachable, exitCode: 1), .unreachable),
            Row("no failure code", FakeRefreshRunner(answering: #"{"outcome":"failed"}"#, exitCode: 1), .unreachable),
            Row("another outcome", FakeRefreshRunner(answering: #"{"outcome":"partial"}"#, exitCode: 2), .unreachable),
        ]

        for row in rows {
            let end = await refresh(row.runner).refresh(catalog: "sample-tools")

            #expect(end == .ended(row.expected), "\(row.name)")
        }
    }

    @Test func cancellingEndsAsStoppedInEveryPhase() async {
        let untouched = FakeRefreshRunner(answering: Self.ok)
        let beforeStart = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await refresh(untouched).refresh(catalog: "sample-tools")
        }.value
        let whileListing = await Task {
            await ClaudeCatalogRefresh(
                runner: untouched, home: URL(filePath: "/sample/home"), locateCommand: { Self.command },
                knownCatalogs: {
                    withUnsafeCurrentTask { $0?.cancel() }
                    return []
                },
                environment: [:]
            ).refresh(catalog: "sample-tools")
        }.value

        #expect(beforeStart == .ended(.stopped))
        #expect(whileListing == .ended(.stopped))
        #expect(untouched.requests.isEmpty)

        let endings: [(String, @Sendable () throws -> ProcessResult)] = [
            ("the runner's cancellation", { throw ProcessRunnerError.cancelled }),
            ("cancelled while queued", { throw CancellationError() }),
            ("ended just before", { ProcessResult(exitCode: 0, stdout: Self.ok, stderr: "") }),
            ("limit reached meanwhile", { throw ProcessRunnerError.timedOut(seconds: 110) }),
        ]
        for (name, ending) in endings {
            let (started, hasStarted) = AsyncStream.makeStream(of: Void.self)
            let (untilCancelled, keepOpen) = AsyncStream.makeStream(of: Void.self)
            let runner = FakeRefreshRunner { _ in
                hasStarted.yield()
                for await _ in untilCancelled {}
                _ = keepOpen
                return try ending()
            }
            let running = Task {
                let end = await refresh(runner).refresh(catalog: "sample-tools")
                hasStarted.finish()
                return end
            }
            for await _ in started { break }
            running.cancel()

            #expect(await running.value == .ended(.stopped), "\(name)")
        }
    }

    @Test func whatHasToHappenBeforeARefreshEndsBeforeTheCommandStarts() async {
        let steps = Mutex<[String]>([])
        let runner = FakeRefreshRunner { _ in
            steps.withLock { $0.append("command") }
            return ProcessResult(exitCode: 0, stdout: Self.ok, stderr: "")
        }
        func refresh(_ before: @escaping @Sendable () -> Void = {}) -> ClaudeCatalogRefresh {
            ClaudeCatalogRefresh(
                runner: runner, home: URL(filePath: "/sample/home"), locateCommand: { Self.command },
                knownCatalogs: { [AIToolsKnownCatalog(name: "sample-tools", refreshBlock: nil)] }, environment: [:],
                beforeRefresh: { catalog in
                    steps.withLock { $0.append(catalog) }
                    before()
                }
            )
        }

        #expect(await refresh().refresh(catalog: "sample-tools") == .ended(.done))
        #expect(await refresh().refresh(catalog: "unlisted") == .ended(.unknownCatalog))
        let stopped = await Task {
            await refresh { withUnsafeCurrentTask { $0?.cancel() } }.refresh(catalog: "sample-tools")
        }.value

        #expect(stopped == .ended(.stopped))
        #expect(steps.withLock { $0 } == ["sample-tools", "command", "sample-tools"])
    }

    @MainActor
    @Test func neitherTheAnswerTextNorTheErrorOutputReachesTheLog() async {
        let secret = "https://git.example.com/private-token.git"
        func answer(_ outcome: String, _ failureCode: String = "error_unknown", exit: Int32) -> ClaudeCatalogRefresh {
            refresh(FakeRefreshRunner(
                answering: #"{"outcome":"\#(outcome)","failureCode":"\#(failureCode)","message":"\#(secret)"}"#,
                exitCode: exit, stderr: secret
            ))
        }
        let cases: [(AIToolsRefreshOutcome, ClaudeCatalogRefresh)] = [
            (.done, answer("ok", exit: 0)),
            (.stopped, refresh(FakeRefreshRunner(throwing: ProcessRunnerError.cancelled))),
            (.tooLong, refresh(FakeRefreshRunner(throwing: ProcessRunnerError.timedOut(seconds: 110)))),
            (.noCommand, refresh(FakeRefreshRunner(answering: Self.ok), command: nil)),
            (.unexpectedAnswer, answer("ok", exit: 1)),
            (.unknownCatalog, answer("failed", "not_configured", exit: 1)),
            (.unreachable, answer("failed", exit: 1)),
        ]
        #expect(cases.map(\.0) == AIToolsRefreshOutcome.allCases)
        #expect(Set(AIToolsRefreshOutcome.allCases.map(ClaudeCatalogRefresh.logLine)).count == cases.count)

        for (outcome, refresher) in cases {
            let seen = Set(LogStore.shared.entries.map(\.id))

            let end = await refresher.refresh(catalog: "sample-tools")
            await Task.yield()

            let added = LogStore.shared.entries.filter { !seen.contains($0.id) }
            let line = ClaudeCatalogRefresh.logLine(for: outcome)
            #expect(end == .ended(outcome))
            #expect(!line.isEmpty && !line.contains(secret), "\(outcome)")
            #expect(added.filter { $0.message == line && $0.category == .process }.count == 1, "\(outcome)")
            #expect(!added.contains { $0.fileText.contains(secret) }, "\(outcome)")
        }
    }

    @MainActor
    @Test func aCommandThatCannotBeStartedIsLoggedOnceWithTheDomainAndCodeOfItsError() async {
        let path = "/private/sample/claude"
        let text = "The sample command is broken"
        let error = NSError(
            domain: NSPOSIXErrorDomain, code: 13,
            userInfo: [NSFilePathErrorKey: path, NSLocalizedDescriptionKey: text]
        )
        let seen = Set(LogStore.shared.entries.map(\.id))

        let end = await refresh(FakeRefreshRunner(throwing: error)).refresh(catalog: "sample-tools")
        await Task.yield()

        let added = LogStore.shared.entries.filter { !seen.contains($0.id) }
        let lines = added.map(\.message).filter { $0.hasPrefix("Claude Code catalog refresh") }
        #expect(end == .ended(.noCommand))
        #expect(lines == ["Claude Code catalog refresh: command could not be started: NSPOSIXErrorDomain, code 13"])
        #expect(!added.contains { $0.fileText.contains(path) || $0.fileText.contains(text) })
    }

    @Test func outputIsNotLoggedAndNoDiagnosticsTraceCoversTheCommand() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "wega-refresh-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let trace = DiagnosticRun(trigger: "test", subjects: [], store: DiagnosticTraceStore(directory: directory))
        let traced = Mutex<[Bool]>([])
        let runner = FakeRefreshRunner { _ in
            traced.withLock { $0.append(UpdateDiagnostics.current != nil) }
            return ProcessResult(exitCode: 0, stdout: Self.ok, stderr: "")
        }

        await UpdateDiagnostics.$current.withValue(trace) {
            _ = await refresh(runner).refresh(catalog: "sample-tools")
        }

        #expect(try #require(runner.requests.first).outputLogging == .suppressed)
        #expect(traced.withLock { $0 } == [false])
    }

    // MARK: Helpers

    private func refresh(
        _ runner: FakeRefreshRunner,
        command: URL? = ClaudeCatalogRefreshTests.command,
        catalogs: [AIToolsKnownCatalog] = [AIToolsKnownCatalog(name: "sample-tools", refreshBlock: nil)],
        environment: [String: String] = [:]
    ) -> ClaudeCatalogRefresh {
        ClaudeCatalogRefresh(
            runner: runner, home: URL(filePath: "/sample/home"), locateCommand: { command },
            knownCatalogs: { catalogs }, environment: environment
        )
    }

    private func sample(_ name: String) throws -> String {
        let fixtures = PackageSourceLocator.packageRoot().appendingPathComponent("Tests/MacUpdaterTests/Fixtures")
        return try String(contentsOf: fixtures.appendingPathComponent("\(name).json"), encoding: .utf8)
    }
}

private struct Row {
    let name: String
    let runner: FakeRefreshRunner
    let expected: AIToolsRefreshOutcome

    init(_ name: String, _ runner: FakeRefreshRunner, _ expected: AIToolsRefreshOutcome) {
        self.name = name
        self.runner = runner
        self.expected = expected
    }
}

private final class FakeRefreshRunner: ProcessRunning, Sendable {
    private let script: @Sendable (ProcessRequest) async throws -> ProcessResult
    private let seen = Mutex<[ProcessRequest]>([])

    init(script: @escaping @Sendable (ProcessRequest) async throws -> ProcessResult) {
        self.script = script
    }

    convenience init(answering stdout: String, exitCode: Int32 = 0, stderr: String = "") {
        self.init { _ in ProcessResult(exitCode: exitCode, stdout: stdout, stderr: stderr) }
    }

    convenience init(throwing error: any Error & Sendable) {
        self.init { _ in throw error }
    }

    var requests: [ProcessRequest] { seen.withLock { $0 } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        seen.withLock { $0.append(request) }
        return try await script(request)
    }

    func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
        AsyncThrowingStream { $0.finish(throwing: CancellationError()) }
    }
}
