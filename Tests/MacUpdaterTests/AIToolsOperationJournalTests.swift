import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Saved operations on AI tools")
struct AIToolsOperationJournalTests {
    private typealias Failure = AIToolsOperationJournalError

    private let time = AIToolsPlanSamples.checkedAt
    private let later = AIToolsPlanSamples.checkedAt.addingTimeInterval(60)
    private let candidateRevision = "0123456789abcdef0123456789abcdef01234567"
    private let otherRevision = "fedcba9876543210fedcba9876543210fedcba98"

    private final class FakeStorage: UpdateJournalStorage {
        private struct Refusal: Error {}
        private let state: Mutex<(data: Data?, refusesWrites: Bool)>

        init(_ text: String? = nil) {
            state = Mutex((text.map { Data($0.utf8) }, false))
        }

        var text: String? { state.withLock { $0.data.map { String(decoding: $0, as: UTF8.self) } } }

        func refuseWrites(_ refuses: Bool) { state.withLock { $0.refusesWrites = refuses } }
        func read() -> Data? { state.withLock { $0.data } }
        func write(_ data: Data) throws {
            try state.withLock {
                if $0.refusesWrites { throw Refusal() }
                $0.data = data
            }
        }
    }

    private func facts(_ version: String?, _ revision: String? = nil) -> AIToolsInstalledFacts {
        AIToolsInstalledFacts(version: version, gitCommitSha: revision)
    }

    // MARK: - Start and finish

    @Test func startIsOnDiskWithWhatWasInstalledBeforeItReturns() async throws {
        let storage = FakeStorage()
        let id = try await AIToolsOperationJournal(storage: storage).start(AIToolsPlanSamples.plan(), at: time)

        let saved = try #require(try await AIToolsOperationJournal(storage: storage).operations().first)
        #expect(saved.id == id)
        #expect(saved.item == AIToolsItem.plugin(AIToolsPlanSamples.identity(), of: .claudeCode).key)
        #expect(saved.previousVersion == "1.9.0")
        #expect(saved.candidateVersion == "1.10.0")
        #expect(saved.startedAt == time)
        #expect(saved.outcome == nil && saved.finishedAt == nil)
    }

    @Test func startThatCannotBeSavedThrowsAndLeavesNothingOpen() async throws {
        let storage = FakeStorage()
        storage.refuseWrites(true)
        let journal = AIToolsOperationJournal(storage: storage)
        await #expect(throws: Failure.notSaved) { try await journal.start(AIToolsPlanSamples.plan(), at: time) }

        storage.refuseWrites(false)
        #expect(try await journal.operations().isEmpty)
        _ = try await journal.start(AIToolsPlanSamples.plan(), at: time)
    }

    @Test(arguments: AIToolsOperationOutcome.allCases)
    func finishSavesTheOutcomeOnce(outcome: AIToolsOperationOutcome) async throws {
        let storage = FakeStorage()
        let journal = AIToolsOperationJournal(storage: storage)
        let id = try await journal.start(AIToolsPlanSamples.plan(), at: time)
        try await journal.finish(id, as: outcome, at: later)

        let saved = try #require(try await AIToolsOperationJournal(storage: storage).operations().first)
        #expect(saved.outcome == outcome)
        #expect(saved.finishedAt == later)
        await #expect(throws: Failure.notOpen) { try await journal.finish(id, as: .failed, at: later) }
        #expect(try await journal.operations().first?.outcome == outcome)
    }

    // MARK: - What a read proves

    private struct Reading {
        let plan: AIToolsOperationPlan
        let now: AIToolsInstalledFacts?
        let outcome: AIToolsOperationOutcome
    }

    @Test func readAfterwardsDecidesTheOutcome() async throws {
        let byVersion = AIToolsPlanSamples.plan()
        let byRevision = AIToolsPlanSamples.plan(installedRevision: otherRevision, candidate: .revision(candidateRevision))
        let unknownBefore = AIToolsPlanSamples.plan(installedVersion: nil)
        let rows = [
            Reading(plan: byVersion, now: facts("1.10.0"), outcome: .updated),
            Reading(plan: byVersion, now: facts("1.9.0"), outcome: .unchanged),
            Reading(plan: byVersion, now: facts("2.0.0"), outcome: .otherTarget),
            Reading(plan: byVersion, now: nil, outcome: .unconfirmed),
            Reading(plan: byVersion, now: facts(nil), outcome: .unconfirmed),
            Reading(plan: byVersion, now: facts(nil, otherRevision), outcome: .unconfirmed),
            Reading(plan: byRevision, now: facts("1.9.0", String(candidateRevision.prefix(12))), outcome: .updated),
            Reading(plan: byRevision, now: facts("1.9.0", otherRevision), outcome: .unchanged),
            Reading(plan: byRevision, now: facts("1.9.0", "aaaaaaaaaaaa"), outcome: .otherTarget),
            Reading(plan: byRevision, now: facts("1.9.0"), outcome: .unconfirmed),
            Reading(plan: unknownBefore, now: facts("1.9.0"), outcome: .unconfirmed),
        ]
        for (index, row) in rows.enumerated() {
            let journal = AIToolsOperationJournal(storage: FakeStorage())
            _ = try await journal.start(row.plan, at: time)
            let record = try #require(try await journal.operations().first)
            #expect(record.outcome(after: row.now) == row.outcome, "row \(index)")
        }
    }

    // MARK: - After a crash

    @Test func interruptedAttemptIsSettledByAReadBeforeANewOne() async throws {
        let storage = FakeStorage()
        let id = try await AIToolsOperationJournal(storage: storage).start(AIToolsPlanSamples.plan(), at: time)

        let restarted = AIToolsOperationJournal(storage: storage)
        #expect(try await restarted.interrupted().map(\.id) == [id])
        await #expect(throws: Failure.earlierAttemptOpen) {
            try await restarted.start(AIToolsPlanSamples.plan(), at: later)
        }
        _ = try await restarted.start(AIToolsPlanSamples.plan(key: "linter@sample-tools"), at: later)

        #expect(try await restarted.settle(id, reading: facts("1.10.0"), at: later) == .updated)
        #expect(try await restarted.interrupted().isEmpty)
        #expect(try await restarted.operations().first?.outcome == .updated)
        _ = try await restarted.start(AIToolsPlanSamples.plan(), at: later)
    }

    @Test func runningOperationIsNotSettledAsInterrupted() async throws {
        let journal = AIToolsOperationJournal(storage: FakeStorage())
        let id = try await journal.start(AIToolsPlanSamples.plan(), at: time)

        #expect(try await journal.interrupted().isEmpty)
        await #expect(throws: Failure.notOpen) { try await journal.settle(id, reading: facts("1.9.0"), at: later) }
        try await journal.finish(id, as: .updated, at: later)
        #expect(try await journal.operations().first?.outcome == .updated)
    }

    @Test func operationWhoseOutcomeCouldNotBeSavedIsLeftToSettle() async throws {
        let storage = FakeStorage()
        let journal = AIToolsOperationJournal(storage: storage)
        let id = try await journal.start(AIToolsPlanSamples.plan(), at: time)
        storage.refuseWrites(true)
        await #expect(throws: Failure.notSaved) { try await journal.finish(id, as: .updated, at: later) }

        storage.refuseWrites(false)
        #expect(try await journal.interrupted().map(\.id) == [id])
    }

    // MARK: - What is saved

    @Test func privateTextsOfThePlanAreNotSaved() async throws {
        let storage = FakeStorage()
        let journal = AIToolsOperationJournal(storage: storage)
        let plan = AIToolsPlanSamples.plan(
            source: AIToolsCatalogSource(kind: .git, address: "github.com/marker/address"),
            installedVersion: "git@github.com:marker/installed",
            candidate: .version("built in /Users/marker/candidate"),
            changes: AIToolsContentChanges(
                changes: [AIToolsContentChange(part: .script, kind: .added, name: "marker/run.sh")], isComplete: true
            )
        )
        _ = try await journal.start(plan, at: time)

        let text = try #require(storage.text)
        #expect(text.contains("formatter@sample-tools"))
        #expect(!text.contains("marker"))
        #expect(try await journal.operations().first?.outcome(after: facts("1.9.0")) == .unconfirmed)
    }

    @Test(arguments: [
        AIToolsPlanSamples.plan(key: "marker/tool@sample-tools"),
        AIToolsPlanSamples.plan(key: "formatter@marker/tools"),
        AIToolsPlanSamples.plan(scope: .other("/Users/marker")),
    ])
    func itemThatCouldHoldAPathOrAnAddressIsNotStarted(plan: AIToolsOperationPlan) async {
        let storage = FakeStorage()
        await #expect(throws: Failure.itemNotAccepted) {
            try await AIToolsOperationJournal(storage: storage).start(plan, at: time)
        }
        #expect(storage.text == nil)
    }

    @Test func savedFileOfTheFirstVersionStillOpens() async throws {
        let journal = AIToolsOperationJournal(storage: FakeStorage("""
        {"schemaVersion":1,"operations":[
          {"id":"6F9619FF-8B86-4011-B42D-00C04FC964FF","item":"ai:plugin:claude-code:user:formatter@sample-tools",
           "previousVersion":"1.9.0","candidateVersion":"1.10.0","startedAt":"2026-12-10T12:00:00Z",
           "finishedAt":"2026-12-10T12:01:00Z","outcome":"otherTarget"},
          {"id":"7F9619FF-8B86-4011-B42D-00C04FC964FF","item":"ai:plugin:claude-code:user:linter@sample-tools",
           "previousRevision":"0123456789ab","startedAt":"2026-12-10T12:02:00Z"}]}
        """))
        let records = try await journal.operations()
        #expect(records.map(\.outcome) == [.otherTarget, nil])
        #expect(records.map(\.previousVersion) == ["1.9.0", nil])
        #expect(try await journal.interrupted().map(\.previousRevision) == ["0123456789ab"])
    }

    // MARK: - The history

    private func saved(_ fields: String) -> String {
        #"{"id":"6F9619FF-8B86-4011-B42D-00C04FC964FF","item":"ai:plugin:claude-code:user:formatter@sample-tools","#
            + #""startedAt":"2026-12-10T12:00:00Z"\#(fields)}"#
    }

    private func file(_ operations: String...) -> FakeStorage {
        FakeStorage(#"{"schemaVersion":1,"operations":[\#(operations.joined(separator: ","))]}"#)
    }

    @Test(arguments: [
        ("", AIToolsOperationState.unknown),
        (#","phase":"planned""#, .stoppedBeforeChange),
        (#","phase":"copyMade""#, .stoppedBeforeChange),
        (#","phase":"running""#, .unknown),
        (#","phase":"verifying""#, .unknown),
        (#","phase":"undone","outcome":"updated""#, .undone),
        (#","phase":"running","outcome":"failed""#, .ended(.failed)),
        (#","outcome":"updated""#, .ended(.updated)),
    ])
    func breakInAPhaseGivesARecognisedStateOrAnOpenQuestion(fields: String, state: AIToolsOperationState) async {
        guard case .loaded(let entries) = await AIToolsOperationJournal(storage: file(saved(fields))).history() else {
            Issue.record("the file did not open")
            return
        }
        #expect(entries.map(\.state) == [state])
        #expect(entries.first?.record.plugin == AIToolsPlanSamples.identity())
    }

    @Test func historyTellsARunningOperationFromOneLeftWithoutAnOutcome() async throws {
        let storage = FakeStorage()
        let journal = AIToolsOperationJournal(storage: storage)
        let id = try await journal.start(AIToolsPlanSamples.plan(), at: time)
        let record = try #require(try await journal.operations().first)

        #expect(await journal.history() == .loaded([.init(record, isRunning: true)]))
        #expect(await AIToolsOperationJournal(storage: storage).history() == .loaded([.init(record, isRunning: false)]))
        #expect(AIToolsOperationHistoryEntry(record, isRunning: true).state == .running)
        #expect(AIToolsOperationHistoryEntry(record, isRunning: false).state == .unknown)

        storage.refuseWrites(true)
        await #expect(throws: Failure.notSaved) { try await journal.finish(id, as: .updated, at: later) }
        #expect(await journal.history() == .loaded([.init(record, isRunning: false)]))
    }

    @Test func phaseAndUndoLinkSurviveTheNextWrite() async throws {
        let original = try #require(UUID(uuidString: "7F9619FF-8B86-4011-B42D-00C04FC964FF"))
        let storage = file(saved(#","phase":"copyMade","undoes":"\#(original)""#))
        _ = try await AIToolsOperationJournal(storage: storage)
            .start(AIToolsPlanSamples.plan(key: "linter@sample-tools"), at: time)

        let records = try await AIToolsOperationJournal(storage: storage).operations()
        #expect(records.map(\.phase) == [.copyMade, .running])
        #expect(records.map(\.undoes) == [original, nil])
    }

    @Test(arguments: [
        "ai:plugin:claude-code:user:marker/tool@sample-tools", "ai:plugin:claude-code:user:tool@/Users/marker",
        "ai:skill:shared:marker", "marker",
    ])
    func itemThatNamesNoPluginGivesNoName(item: String) async throws {
        let journal = AIToolsOperationJournal(storage: file(
            #"{"id":"6F9619FF-8B86-4011-B42D-00C04FC964FF","item":"\#(item)","startedAt":"2026-12-10T12:00:00Z"}"#
        ))
        #expect(try #require(try await journal.operations().first).plugin == nil)
    }

    @Test(arguments: ["{\"operations\":[", "[]", "{\"schemaVersion\":2,\"operations\":[]}"])
    func unreadableFileIsReportedAndKept(text: String) async {
        let storage = FakeStorage(text)
        let journal = AIToolsOperationJournal(storage: storage)
        await #expect(throws: Failure.unreadable) { try await journal.operations() }
        #expect(await journal.history() == .unreadable)
        await #expect(throws: Failure.unreadable) { try await journal.start(AIToolsPlanSamples.plan(), at: time) }
        await #expect(throws: Failure.unreadable) { try await journal.settle(UUID(), reading: nil, at: time) }
        #expect(storage.text == text)
    }

    @Test func onlyTheOldestEndedOperationsAreDropped() async throws {
        let ended = (0..<AIToolsOperationJournal.capacity).map { index in
            """
            {"id":"\(UUID())","item":"ai:\(index)","startedAt":"2026-12-10T12:00:00Z","outcome":"updated"}
            """
        }
        let open = #"{"id":"\#(UUID())","item":"ai:open","startedAt":"2026-12-10T11:00:00Z"}"#
        let storage = FakeStorage(#"{"schemaVersion":1,"operations":[\#(([open] + ended).joined(separator: ","))]}"#)
        let journal = AIToolsOperationJournal(storage: storage)
        let id = try await journal.start(AIToolsPlanSamples.plan(), at: time)

        let records = try await journal.operations()
        #expect(records.count == AIToolsOperationJournal.capacity)
        #expect(records.first?.item == "ai:open")
        #expect(records.dropFirst().first?.item == "ai:2")
        #expect(records.last?.id == id)
    }

    // MARK: - The file

    @Test func fileIsPrivateAndTheHistoryOfAppUpdatesIsUntouched() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = UpdateRunJournal(fileURL: directory.appendingPathComponent("update-history.json"))
        history.record(UpdateJournalEntry(finishedAt: time, trigger: .manual, items: []))
        let file = directory.appendingPathComponent(AIToolsOperationJournal.fileName)
        _ = try await AIToolsOperationJournal(fileURL: file).start(AIToolsPlanSamples.plan(), at: time)

        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(history.entries().count == 1)
        #expect(try await AIToolsOperationJournal(fileURL: file).operations().count == 1)
        #expect(AIToolsOperationJournal.defaultFileURL.deletingLastPathComponent()
            == UpdateRunJournal.defaultFileURL.deletingLastPathComponent())
        #expect(AIToolsOperationJournal.defaultFileURL != UpdateRunJournal.defaultFileURL)
    }
}
