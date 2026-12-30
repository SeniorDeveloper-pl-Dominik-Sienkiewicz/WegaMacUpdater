import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("AI operations in the history")
struct AIToolsHistoryTests {
    private static let noon = Date(timeIntervalSince1970: 1_796_904_000)

    private struct FixedStorage: UpdateJournalStorage {
        let text: String
        func read() -> Data? { Data(text.utf8) }
        func write(_ data: Data) throws { throw CocoaError(.fileWriteNoPermission) }
    }

    private static func operation(_ fields: String, minutes: Int = 0, item: String = "formatter@sample-tools") -> String {
        let date = noon.addingTimeInterval(Double(minutes) * 60).formatted(.iso8601)
        return #"{"id":"\#(UUID())","item":"ai:plugin:claude-code:user:\#(item)","startedAt":"\#(date)","#
            + #""previousVersion":"1.9.0","candidateVersion":"1.10.0"\#(fields)}"#
    }

    private func entries(_ operations: String...) async throws -> [AIToolsOperationHistoryEntry] {
        let text = #"{"schemaVersion":1,"operations":[\#(operations.joined(separator: ","))]}"#
        guard case .loaded(let entries) = await AIToolsOperationJournal(storage: FixedStorage(text: text)).history() else {
            Issue.record("the file did not open")
            return []
        }
        return entries
    }

    private func text(_ fields: String) async throws -> AIToolsHistoryText {
        let entry = try #require(try await entries(Self.operation(fields)).first)
        return withLanguage(.pl) { AIToolsHistoryText(entry) }
    }

    // MARK: Words

    @Test func anUpdateNamesThePluginBothVersionsAndWhatClaudeCodeStillNeeds() async throws {
        let text = try await text(#","outcome":"updated""#)
        #expect(text.name == "formatter")
        #expect(text.detail == "Claude Code · sample-tools · 1.9.0 → 1.10.0")
        #expect(text.outcome.status == "Zaktualizowano")
        #expect(text.outcome.note?.contains("nową sesję") == true)
        #expect(text.outcome.tone == .good)
    }

    /// Only a confirmed update may say that the new version is there.
    @Test(arguments: [
        #","outcome":"unchanged""#, #","outcome":"otherTarget""#, #","outcome":"failed""#,
        #","outcome":"unconfirmed""#, #","phase":"planned""#, #","phase":"copyMade""#,
        #","phase":"running""#, #","phase":"verifying""#, "",
    ])
    func whatWasNotConfirmedIsNamedAsAPlan(fields: String) async throws {
        let text = try await text(fields)
        #expect(text.detail == "Claude Code · sample-tools · Plan: 1.9.0 → 1.10.0")
        #expect(text.outcome.status != "Zaktualizowano")
        #expect(text.outcome.tone != .good)
        #expect(text.outcome.note?.contains("nową sesję") != true)
    }

    @Test func everyEndHasItsOwnWords() async throws {
        var statuses: [String] = []
        for outcome in AIToolsOperationOutcome.allCases {
            statuses.append(try await text(#","outcome":"\#(outcome.rawValue)""#).outcome.status)
        }
        for phase in ["planned", "running"] {
            statuses.append(try await text(#","phase":"\#(phase)""#).outcome.status)
        }
        #expect(!statuses.contains(""))
        #expect(Set(statuses).count == statuses.count)
    }

    @Test func anUndoneUpdateNamesTheVersionThatIsBack() async throws {
        let text = try await text(#","outcome":"updated","phase":"undone""#)
        #expect(text.detail == "Claude Code · sample-tools · Przywrócona wersja: 1.9.0")
        #expect(text.outcome.note == nil)
    }

    @Test func anItemWithoutAPluginNameIsNotShownRaw() async throws {
        let entry = try #require(try await entries(Self.operation("", item: "/Users/marker/tool")).first)
        let text = withLanguage(.pl) { AIToolsHistoryText(entry) }
        #expect(!text.name.isEmpty)
        #expect(!(text.name + text.detail).contains("marker"))
    }

    // MARK: Skills, uv tools and models

    private func change(_ key: String, _ fields: String) async throws -> AIToolsHistoryText {
        let operation = #"{"id":"\#(UUID())","item":"\#(key)","startedAt":"\#(Self.noon.formatted(.iso8601))","#
            + #""previousRevision":"\#(String(repeating: "a", count: 40))","candidateRevision":"\#(String(repeating: "b", count: 40))"\#(fields)}"#
        let entry = try #require(try await entries(operation).first)
        return withLanguage(.pl) { AIToolsHistoryText(entry) }
    }

    @Test(arguments: [
        ("ai:skill:shared:reviewer", "Aktualizacja skilla", "Cofnięcie aktualizacji skilla", "reviewer", "Skill · wspólny folder"),
        ("ai:uv:sample-server", "Aktualizacja narzędzia", "Cofnięcie aktualizacji narzędzia", "sample-server", "Program · uv"),
        ("ai:model:sample%3A7b", "Ponowne pobranie modelu", "Cofnięcie pobrania modelu", "sample:7b", "Model · Ollama"),
    ])
    func eachKindHasItsOwnHeadingNameAndSource(key: String, update: String, undo: String, name: String, source: String) async throws {
        let ended = try await change(key, #","outcome":"updated","phase":"verifying""#)
        #expect(ended.heading == update)
        #expect(ended.name == name)
        #expect(ended.detail == "\(source) · aaaaaaaaaaaa → bbbbbbbbbbbb")
        #expect(ended.outcome == .init("Zaktualizowano", .good))
        let undone = try await change(key, #","outcome":"updated","phase":"verifying","undoes":"\#(UUID())""#)
        #expect(undone.heading == undo)
        #expect(undone.outcome == .init("Przywrócono", .good))
    }

    @Test func aChangeStoppedBeforeAnythingWasReplacedIsNotAFailedOrFinishedOne() async throws {
        for phase in ["planned", "copyMade"] {
            for outcome in ["", #","outcome":"unchanged""#] {
                let text = try await change("ai:skill:shared:reviewer", #"\#(outcome),"phase":"\#(phase)""#)
                #expect(text.outcome == .init("Przerwano przed zmianą", .uncertain, "Nic się nie zmieniło."), "\(phase) \(outcome)")
            }
        }
        let finished = try await change("ai:skill:shared:reviewer", #","outcome":"unchanged","phase":"verifying""#)
        #expect(finished.outcome.status == "Bez zmiany")
    }

    @Test func noEndOfASkillSpeaksOfPluginsOrClaudeCode() async throws {
        let ends = AIToolsOperationOutcome.allCases.map { #","outcome":"\#($0.rawValue)","phase":"verifying""# }
            + [#","phase":"planned""#, #","phase":"running""#, #","outcome":"updated","phase":"undone""#]
        for end in ends {
            let text = try await change("ai:skill:shared:reviewer", end)
            let all = [text.heading, text.name, text.detail, text.outcome.status, text.outcome.note ?? ""].joined(separator: " ").lowercased()
            #expect(!all.contains("plugin") && !all.contains("claude"), "\(end)")
        }
    }

    // MARK: Order and filter

    @Test func appUpdatesAndAIOperationsShareOneOrderAndTheFilterLeavesOnlyTheLatter() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let ended = Self.noon.addingTimeInterval(7200).formatted(.iso8601)
        let operations = try await entries(
            Self.operation("", minutes: -1440),
            Self.operation(#","outcome":"updated","finishedAt":"\#(ended)""#, minutes: -5)
        )
        try #require(operations.count == 2)
        let runs = [0.0, 3600, 10_800].map {
            UpdateJournalEntry(finishedAt: Self.noon.addingTimeInterval($0), trigger: .manual, items: [])
        }
        let apps = UpdateHistoryTimeline.days(runs: runs, operations: [], calendar: calendar)

        let all = AIToolsHistoryDay.days(apps: apps, aiTools: operations, filter: .all, calendar: calendar)
        #expect(all.map { $0.entries.map(\.id) } == [
            [.app(2), .aiTools(operations[1].id), .app(1), .app(0)], [.aiTools(operations[0].id)],
        ])
        let onlyAI = AIToolsHistoryDay.days(apps: apps, aiTools: operations, filter: .aiTools, calendar: calendar)
        #expect(onlyAI.map { $0.entries.map(\.id) } == [[.aiTools(operations[1].id)], [.aiTools(operations[0].id)]])
        let onlyApps = AIToolsHistoryDay.days(apps: apps, aiTools: [], filter: .all, calendar: calendar)
        #expect(onlyApps.map { $0.entries.map(\.id) } == [[.app(2), .app(1), .app(0)]])
    }
}
