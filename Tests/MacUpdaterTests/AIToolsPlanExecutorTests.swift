import Foundation
import Synchronization
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("Running one planned plugin update")
struct AIToolsPlanExecutorTests {
    private static let ok = #"{"outcome":"ok"}"#
    private static let failure = #"{"outcome":"failed"}"#
    private static let before = AIToolsInstalledFacts(version: "1.9.0", gitCommitSha: nil)
    private static let after = AIToolsInstalledFacts(version: "1.10.0", gitCommitSha: nil)

    // MARK: The command

    @Test func runsOneCommandWithTheExactArgumentsAndAClosedEnvironment() async throws {
        let bench = Bench(environment: [
            "USER": "sample", "LANG": "pl_PL.UTF-8", "HOME": "/elsewhere", "PATH": "/elsewhere/bin",
            "ANTHROPIC_API_KEY": "not-passed",
        ])

        let end = await bench.run(AIToolsPlanSamples.plan(key: "maister@maister-plugins"))

        let request = try #require(bench.requests.first)
        #expect(end == .ended(.updated, command: .done))
        #expect(bench.requests.count == 1)
        #expect(request.executableURL == Bench.command)
        #expect(request.arguments == ["plugin", "update", "maister@maister-plugins", "--scope", "user", "--json"])
        #expect(request.environment == [
            "HOME": "/sample/home", "USER": "sample", "LANG": "pl_PL.UTF-8",
            "PATH": "/opt/sample/bin:" + SystemPaths.homebrewProcessPath,
            "GIT_TERMINAL_PROMPT": "0", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "DISABLE_TELEMETRY": "1",
            "DISABLE_ERROR_REPORTING": "1", "DISABLE_AUTOUPDATER": "1",
        ])
        #expect(!request.inheritParentEnvironment)
        #expect(request.standardInput == .nullDevice)
        #expect(request.outputLogging == .suppressed)
        #expect(request.timeout == 110)
        #expect(request.idleTimeout == 110)
        #expect(request.outputDrainLimit == 2)
    }

    @Test func readsComparesAdmitsAndRecordsBeforeTheCommandAndReadsAgainAfterIt() async {
        let bench = Bench()

        _ = await bench.run()

        #expect(bench.steps == ["read plan", "admission", "journal start", "command", "read installed", "journal updated"])
    }

    // MARK: Stops before the command

    @Test func aChangedStateStopsBeforeAdmission() async {
        let changed = Bench(readPlan: { AIToolsPlanSamples.plan(candidate: .version("1.11.0")) })
        let gone = Bench(readPlan: { nil })
        let unreadable = Bench(readPlan: { throw CocoaError(.fileReadNoPermission) })

        #expect(await changed.run() == .notStarted(.changed([.candidate])))
        #expect(await gone.run() == .notStarted(.changed([.nothingToPlan])))
        #expect(await unreadable.run() == .notStarted(.stateUnreadable))
        for bench in [changed, gone, unreadable] {
            #expect(bench.steps == ["read plan"])
        }
    }

    @Test func aRefusalOrMissingConsentStopsBeforeTheRecord() async {
        let refused = Bench(admission: { _, _ in .refused(.localChanges) })
        let unasked = Bench(admission: { _, _ in .needsConsent([.hooks]) })

        #expect(await refused.run() == .notStarted(.refused(.localChanges)))
        #expect(await unasked.run() == .notStarted(.needsConsent))
        for bench in [refused, unasked] {
            #expect(bench.steps == ["read plan", "admission"])
        }
    }

    @Test func admissionJudgesThePlanTheConsentWasGivenFor() async {
        let shown = AIToolsPlanSamples.plan()
        let laterCheck = AIToolsOperationPlan(
            identity: shown.identity, source: shown.source, installed: shown.installed, candidate: shown.candidate,
            evidence: AIToolsEvidence(source: .pluginManifest, offered: shown.candidate, catalogDate: nil, comparedBy: .version),
            method: shown.method, changes: shown.changes
        )
        let bench = Bench(
            readPlan: { laterCheck },
            admission: { plan, consent in consent?.plan == plan ? .admitted : .needsConsent([.hooks]) }
        )

        let end = await bench.run(shown, consent: AIToolsUpdateConsent(points: [.hooks], plan: shown))

        #expect(end == .ended(.updated, command: .done))
    }

    @Test func aNameThatReadsAsAnOptionOrAScopeOtherThanTheUsersIsRefusedEvenWhenAdmitted() async {
        let cases: [(AIToolsOperationPlan, AIToolsRefusal)] = [
            (AIToolsPlanSamples.plan(key: "--yes@sample-tools"), .nameNotAccepted),
            (AIToolsPlanSamples.plan(key: "formatter@-tools"), .nameNotAccepted),
            (AIToolsPlanSamples.plan(scope: .managed), .managedScope),
            (AIToolsPlanSamples.plan(scope: .project), .otherScope),
        ]
        for (plan, refusal) in cases {
            let bench = Bench(readPlan: { plan })

            #expect(await bench.run(plan) == .notStarted(.refused(refusal)))
            #expect(bench.requests.isEmpty, "\(refusal)")
            #expect(!bench.steps.contains("journal start"), "\(refusal)")
        }
    }

    @Test func aMissingCommandOrAStartThatWasNotSavedRunsNothing() async {
        let missing = Bench(command: nil)
        let unsaved = Bench(startError: CocoaError(.fileWriteOutOfSpace))

        #expect(await missing.run() == .notStarted(.noCommand))
        #expect(await unsaved.run() == .notStarted(.startNotSaved))
        #expect(!missing.steps.contains("journal start"))
        #expect(unsaved.steps == ["read plan", "admission", "journal start"])
        #expect(missing.requests.isEmpty && unsaved.requests.isEmpty)
    }

    @Test func anEarlierUpdateWithoutAKnownEndIsNotToldAsAFailureToSave() async {
        let bench = Bench(startError: AIToolsOperationJournalError.earlierAttemptOpen)

        #expect(await bench.run() == .notStarted(.earlierChangeOpen))
        #expect(bench.requests.isEmpty)
    }

    // MARK: The outcome

    @Test func whatIsInstalledAfterwardsDecidesTheOutcome() async {
        let other = AIToolsInstalledFacts(version: "1.11.0", gitCommitSha: nil)
        let nothing = AIToolsInstalledFacts(version: nil, gitCommitSha: nil)
        let rows = [
            Row("candidate", Self.after, Self.ok, 0, .updated, .done),
            Row("candidate despite a failure", Self.after, Self.failure, 1, .updated, .failed),
            Row("candidate, unreadable answer", Self.after, "Updated!", 0, .updated, .unexpectedAnswer),
            Row("old version, exit 0", Self.before, Self.ok, 0, .unchanged, .done),
            Row("old version, unreadable answer", Self.before, "", 0, .unchanged, .unexpectedAnswer),
            Row("old version, ok with exit 1", Self.before, Self.ok, 1, .unchanged, .unexpectedAnswer),
            Row("old version after a failure", Self.before, Self.failure, 1, .failed, .failed),
            Row("another version", other, Self.ok, 0, .otherTarget, .done),
            Row("no facts", nothing, Self.ok, 0, .unconfirmed, .done),
            Row("cannot be told", nil, Self.failure, 1, .unconfirmed, .failed),
        ]
        for row in rows {
            let bench = Bench(
                answer: { ProcessResult(exitCode: row.exitCode, stdout: row.answer, stderr: "") },
                readInstalled: { row.installed }
            )

            #expect(await bench.run() == .ended(row.outcome, command: row.command), "\(row.name)")
            #expect(bench.finished == [row.outcome], "\(row.name)")
        }
    }

    /// Answers of Claude Code 2.1.358. It says "ok" also when it had nothing newer to install.
    @Test func realAnswersWithoutAnUpdateAreNeverToldAsOne() async throws {
        let upToDate = try sample("claude-update-up-to-date")
        let notFound = try sample("claude-update-not-found")
        let current = Bench(
            answer: { ProcessResult(exitCode: 0, stdout: upToDate, stderr: "") }, readInstalled: { Self.before }
        )
        let unknown = Bench(
            answer: { ProcessResult(exitCode: 1, stdout: notFound, stderr: "") }, readInstalled: { Self.before }
        )

        #expect(await current.run() == .ended(.unchanged, command: .done))
        #expect(await unknown.run() == .ended(.failed, command: .failed))
    }

    private func sample(_ name: String) throws -> String {
        let fixtures = PackageSourceLocator.packageRoot().appendingPathComponent("Tests/MacUpdaterTests/Fixtures")
        return try String(contentsOf: fixtures.appendingPathComponent("\(name).json"), encoding: .utf8)
    }

    @Test func aFailedReadAfterwardsIsUnconfirmed() async {
        let bench = Bench(readInstalled: { throw CocoaError(.fileReadCorruptFile) })

        #expect(await bench.run() == .ended(.unconfirmed, command: .done))
        #expect(bench.finished == [.unconfirmed])
    }

    @Test func aRevisionIsConfirmedByTheInstalledRevisionInEitherLength() async {
        let full = String(repeating: "ab12", count: 10)
        let old = String(repeating: "cd34", count: 10)
        let plan = AIToolsPlanSamples.plan(installedVersion: "1.0.0", installedRevision: old, candidate: .revision(full))
        let rows: [(AIToolsInstalledFacts, AIToolsOperationOutcome)] = [
            (AIToolsInstalledFacts(version: "1.0.0", gitCommitSha: full), .updated),
            (AIToolsInstalledFacts(version: String(full.prefix(12)), gitCommitSha: nil), .updated),
            (AIToolsInstalledFacts(version: "1.0.0", gitCommitSha: old), .unchanged),
            (AIToolsInstalledFacts(version: "1.0.0", gitCommitSha: String(repeating: "ef56", count: 10)), .otherTarget),
            (AIToolsInstalledFacts(version: "1.1.0", gitCommitSha: nil), .unconfirmed),
        ]
        let withoutRevision = AIToolsInstalledFacts(version: "1.0.0", gitCommitSha: nil)
        let unknownBefore = AIToolsPlanSamples.plan(installedVersion: "1.0.0", candidate: .revision(full))
        let sameVersion = Bench(readPlan: { unknownBefore }, readInstalled: { withoutRevision })
        #expect(await sameVersion.run(unknownBefore) == .ended(.unconfirmed, command: .done))
        for (installed, outcome) in rows {
            let bench = Bench(readPlan: { plan }, readInstalled: { installed })

            #expect(await bench.run(plan) == .ended(outcome, command: .done), "\(installed)")
        }
    }

    @Test func aLimitIsSettledByAReadAndACommandThatNeverStartedIsAFailure() async {
        let total = Bench(answer: { throw ProcessRunnerError.timedOut(seconds: 110) }, readInstalled: { Self.before })
        let idle = Bench(answer: { throw ProcessRunnerError.idleTimedOut(seconds: 110) })
        let broken = Bench(answer: { throw CocoaError(.fileNoSuchFile) }, readInstalled: { Self.before })

        #expect(await total.run() == .ended(.unchanged, command: .tooLong))
        #expect(await idle.run() == .ended(.updated, command: .tooLong))
        #expect(await broken.run() == .ended(.failed, command: .couldNotStart))
        #expect(broken.finished == [.failed])
    }

    @Test func anOutcomeThatCannotBeSavedIsStillReported() async {
        let bench = Bench(finishError: CocoaError(.fileWriteOutOfSpace))

        #expect(await bench.run() == .ended(.updated, command: .done))
    }

    // MARK: Cancellation

    @Test func cancellingBeforeTheRecordStartsNothing() async {
        let reading = Bench(readPlan: {
            withUnsafeCurrentTask { $0?.cancel() }
            throw CancellationError()
        })
        let admitting = Bench(admission: { _, _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return .admitted
        })

        for bench in [reading, admitting] {
            #expect(await Task { await bench.run() }.value == .notStarted(.stopped))
            #expect(!bench.steps.contains("journal start"))
            #expect(bench.requests.isEmpty)
        }
    }

    @Test func cancellingTheCommandStillReadsAndRecordsWhatIsInstalled() async {
        let bench = Bench(
            answer: {
                withUnsafeCurrentTask { $0?.cancel() }
                throw ProcessRunnerError.cancelled
            },
            readInstalled: {
                try Task.checkCancellation()
                return Self.before
            }
        )

        #expect(await Task { await bench.run() }.value == .ended(.unchanged, command: .stopped))
        #expect(bench.finished == [.unchanged])
    }

    @Test func cancellingWhileTheStartIsSavedRunsNoCommandAndClosesTheRecord() async {
        let bench = Bench(readInstalled: { Self.before }, onStart: { withUnsafeCurrentTask { $0?.cancel() } })

        #expect(await Task { await bench.run() }.value == .ended(.unchanged, command: .stopped))
        #expect(bench.requests.isEmpty)
        #expect(bench.finished == [.unchanged])
    }

    // MARK: One write at a time

    @Test func twoRunsForOneInstallGiveOneCommandAndAnotherInstallIsNotHeld() async {
        let (reached, hasReached) = AsyncStream.makeStream(of: Void.self)
        let (released, release) = AsyncStream.makeStream(of: Void.self)
        let isFirstRead = Mutex(true)
        let other = AIToolsPlanSamples.plan(key: "linter@sample-tools")
        let bench = Bench(readPlanOf: { identity in
            guard identity != other.identity else { return other }
            let isFirst = isFirstRead.withLock { first in
                defer { first = false }
                return first
            }
            if isFirst {
                hasReached.yield()
                for await _ in released { break }
            }
            return AIToolsPlanSamples.plan()
        })

        let first = Task {
            let end = await bench.run()
            hasReached.finish()
            return end
        }
        for await _ in reached { break }
        let second = await bench.run()
        let elsewhere = await bench.run(other)
        release.yield()

        #expect(second == .notStarted(.alreadyRunning))
        #expect(elsewhere == .ended(.updated, command: .done))
        #expect(await first.value == .ended(.updated, command: .done))
        #expect(bench.requests.map { $0.arguments[2] } == ["linter@sample-tools", "formatter@sample-tools"])
        #expect(await bench.run() == .ended(.updated, command: .done), "the install is free again")
    }

    // MARK: Privacy

    @MainActor
    @Test func theTextOfTheCommandReachesNoLogLineAndNoDiagnosticsTrace() async throws {
        let secret = "https://git.example.com/private-token.git"
        let directory = FileManager.default.temporaryDirectory.appending(path: "wega-plan-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let trace = DiagnosticRun(trigger: "test", subjects: [], store: DiagnosticTraceStore(directory: directory))
        let traced = Mutex<[Bool]>([])
        let brokenStart = NSError(domain: NSPOSIXErrorDomain, code: 13, userInfo: [NSLocalizedDescriptionKey: secret])
        let answers: [(AIToolsCommandEnd, @Sendable () throws -> ProcessResult)] = [
            (.done, { ProcessResult(exitCode: 0, stdout: #"{"outcome":"ok","message":"\#(secret)"}"#, stderr: secret) }),
            (.failed, { ProcessResult(exitCode: 1, stdout: #"{"outcome":"\#(secret)"}"#, stderr: secret) }),
            (.unexpectedAnswer, { ProcessResult(exitCode: 1, stdout: secret, stderr: secret) }),
            (.couldNotStart, { throw brokenStart }),
        ]

        for (command, answer) in answers {
            let bench = Bench(answer: {
                traced.withLock { $0.append(UpdateDiagnostics.current != nil) }
                return try answer()
            })
            let seen = Set(LogStore.shared.entries.map(\.id))

            let end = await UpdateDiagnostics.$current.withValue(trace) { await bench.run() }
            await Task.yield()

            let added = LogStore.shared.entries.filter { !seen.contains($0.id) }
            let outcome = try #require(bench.finished.first)
            #expect(end == .ended(outcome, command: command))
            #expect(added.contains {
                $0.operationID == bench.operation
                    && $0.message == AIToolsPlanExecutor.logLine(for: outcome, command: command)
            }, "\(command)")
            #expect(!added.contains { $0.fileText.contains(secret) }, "\(command)")
        }
        #expect(traced.withLock { $0 } == [false, false, false, false])
    }
}

private struct Row {
    let name: String
    let installed: AIToolsInstalledFacts?
    let answer: String
    let exitCode: Int32
    let outcome: AIToolsOperationOutcome
    let command: AIToolsCommandEnd

    init(
        _ name: String, _ installed: AIToolsInstalledFacts?, _ answer: String, _ exitCode: Int32,
        _ outcome: AIToolsOperationOutcome, _ command: AIToolsCommandEnd
    ) {
        self.name = name
        self.installed = installed
        self.answer = answer
        self.exitCode = exitCode
        self.outcome = outcome
        self.command = command
    }
}

/// One executor with doubles that write down the order they were asked in.
private final class Bench: AIToolsAdmitting, AIToolsOperationJournaling, ProcessRunning {
    typealias Admission = @Sendable (AIToolsOperationPlan, AIToolsUpdateConsent?) -> AIToolsAdmission

    static let command = URL(filePath: "/opt/sample/bin/claude")

    let operation = UUID()
    private let commandURL: URL?
    private let environment: [String: String]
    private let answer: @Sendable () async throws -> ProcessResult
    private let readPlan: @Sendable (AIToolsPluginIdentity) async throws -> AIToolsOperationPlan?
    private let readInstalled: @Sendable () async throws -> AIToolsInstalledFacts?
    private let admit: Admission
    private let onStart: @Sendable () -> Void
    private let startError: (any Error)?
    private let finishError: CocoaError?
    private let seenSteps = Mutex<[String]>([])
    private let seenRequests = Mutex<[ProcessRequest]>([])
    private let seenOutcomes = Mutex<[AIToolsOperationOutcome]>([])
    private let executor = Mutex<AIToolsPlanExecutor?>(nil)

    init(
        command: URL? = Bench.command,
        environment: [String: String] = [:],
        answer: @escaping @Sendable () async throws -> ProcessResult = {
            ProcessResult(exitCode: 0, stdout: #"{"outcome":"ok"}"#, stderr: "")
        },
        readPlan: (@Sendable () async throws -> AIToolsOperationPlan?)? = nil,
        readPlanOf: @escaping @Sendable (AIToolsPluginIdentity) async throws -> AIToolsOperationPlan? = {
            AIToolsPlanSamples.plan(key: $0.claudeKey, scope: $0.scope)
        },
        readInstalled: @escaping @Sendable () async throws -> AIToolsInstalledFacts? = {
            AIToolsInstalledFacts(version: "1.10.0", gitCommitSha: nil)
        },
        admission: @escaping Admission = { _, _ in .admitted },
        onStart: @escaping @Sendable () -> Void = {},
        startError: (any Error)? = nil,
        finishError: CocoaError? = nil
    ) {
        commandURL = command
        self.environment = environment
        self.answer = answer
        if let readPlan {
            self.readPlan = { _ in try await readPlan() }
        } else {
            self.readPlan = readPlanOf
        }
        self.readInstalled = readInstalled
        admit = admission
        self.onStart = onStart
        self.startError = startError
        self.finishError = finishError
    }

    var steps: [String] { seenSteps.withLock { $0 } }
    var requests: [ProcessRequest] { seenRequests.withLock { $0 } }
    var finished: [AIToolsOperationOutcome] { seenOutcomes.withLock { $0 } }

    func run(
        _ plan: AIToolsOperationPlan = AIToolsPlanSamples.plan(),
        consent: AIToolsUpdateConsent? = nil
    ) async -> AIToolsExecutionEnd {
        await sharedExecutor().run(plan, consent: consent)
    }

    private func sharedExecutor() -> AIToolsPlanExecutor {
        executor.withLock { existing in
            if let existing { return existing }
            let made = AIToolsPlanExecutor(AIToolsPlanExecutor.Dependencies(
                runner: self, home: URL(filePath: "/sample/home"), locateCommand: { [commandURL] in commandURL },
                environment: environment,
                readPlan: { [self] identity in
                    note("read plan")
                    return try await readPlan(identity)
                },
                readInstalled: { [self] _ in
                    note("read installed")
                    return try await readInstalled()
                },
                admission: self, journal: self, now: { AIToolsPlanSamples.checkedAt }
            ))
            existing = made
            return made
        }
    }

    private func note(_ step: String) {
        seenSteps.withLock { $0.append(step) }
    }

    func admission(of plan: AIToolsOperationPlan, consent: AIToolsUpdateConsent?) async -> AIToolsAdmission {
        note("admission")
        return admit(plan, consent)
    }

    func start(_ plan: AIToolsOperationPlan, at time: Date) async throws -> UUID {
        note("journal start")
        onStart()
        if let startError { throw startError }
        return operation
    }

    func finish(_ operation: UUID, as outcome: AIToolsOperationOutcome, at time: Date) async throws {
        note("journal \(outcome.rawValue)")
        try Task.checkCancellation()
        if let finishError { throw finishError }
        seenOutcomes.withLock { $0.append(outcome) }
    }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        note("command")
        seenRequests.withLock { $0.append(request) }
        return try await answer()
    }

    func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
        AsyncThrowingStream { $0.finish(throwing: CancellationError()) }
    }
}
