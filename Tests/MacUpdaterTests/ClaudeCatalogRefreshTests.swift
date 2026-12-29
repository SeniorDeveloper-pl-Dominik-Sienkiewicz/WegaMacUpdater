import Foundation
import Synchronization
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("Refreshing one Claude Code catalog")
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
