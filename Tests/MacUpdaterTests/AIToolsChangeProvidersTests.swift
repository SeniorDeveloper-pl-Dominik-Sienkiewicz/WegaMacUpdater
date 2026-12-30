import Foundation
import Testing
@testable import MacUpdaterCore

/// The parts of a change joined as in the app, over temporary folders.
@Suite("Choice of who makes a change of AI tools")
final class AIToolsChangeProvidersTests {
    private let sandbox: SkillCLISandbox
    private let journal: AIToolsOperationJournal
    private let copies: AIToolsRecoveryCopies
    private let providers: AIToolsChangeProviders

    init() throws {
        sandbox = try SkillCLISandbox()
        let home = sandbox.fixture.home
        journal = AIToolsOperationJournal(fileURL: home.appending(path: "wega/history.json"))
        copies = AIToolsRecoveryCopies(root: home.appending(path: "wega/copies"), history: journal)
        providers = AIToolsChangeProviders(
            skillsCLI: sandbox.provider(),
            gitCopies: SkillGitChangeProvider(home: home, git: nil, runner: sandbox),
            uvTools: UVToolChangeProvider(.init(runner: sandbox, home: home, environment: [:], uvCandidates: [])),
            models: OllamaChangeProvider(),
            restore: AIToolsRestoreProvider(copies: copies, history: journal, home: home)
        )
    }

    deinit { sandbox.tearDown() }

    private var executor: AIToolsChangeExecutor {
        AIToolsChangeExecutor(provider: { [providers] in providers.provider(for: $0) }, copies: copies, journal: journal)
    }

    private func plan(_ target: AIToolsChangeTarget) async throws -> AIToolsChangePlan {
        let provider = try #require(providers.provider(for: target))
        guard case .ready(let plan) = try await provider.finding(for: target) else { throw CocoaError(.featureUnsupported) }
        return plan
    }

    private func greeting() throws -> String {
        try String(contentsOf: sandbox.url(".agents/skills/demo/SKILL.md"), encoding: .utf8)
    }

    @Test func eachKindOfItemHasItsOwnProvider() {
        #expect(providers.provider(for: .update(.uvTool(name: "ruff"))) is UVToolChangeProvider)
        #expect(providers.provider(for: .update(.model(name: "llama3.2:1b"))) is OllamaChangeProvider)
        #expect(providers.provider(for: .undo(UUID())) is AIToolsRestoreProvider)
        #expect(providers.provider(for: .update(.agentCLI(.codex))) == nil)
        #expect(providers.provider(for: .update(.geminiExtension(name: "demo"))) == nil)
        #expect(providers.provider(reading: .uvTool(name: "ruff")) is UVToolChangeProvider)
    }

    @Test func aSkillOutsideTheRecordOfTheSkillsCLIBelongsToGit() throws {
        let unrecorded = AIToolsItem.skill(name: "mine", agent: nil)
        #expect(providers.provider(for: .update(SkillCLISandbox.item)) is SkillCLIChangeProvider)
        #expect(providers.provider(for: .update(unrecorded)) is SkillGitChangeProvider)

        try sandbox.fixture.write("{", to: ".agents/.skill-lock.json")
        #expect(providers.provider(for: .update(unrecorded)) is SkillCLIChangeProvider, "an unreadable record may name it")
    }

    @Test func anUpdateOfTheSkillsCLIIsTakenBackFromItsPrivateCopy() async throws {
        let before = try greeting()
        let lockBefore = try Data(contentsOf: sandbox.url(".agents/.skill-lock.json"))

        let update = await executor.run(try await plan(.update(SkillCLISandbox.item)), consents: [.uncheckedContent]) { _ in }
        #expect(update == .ended(.updated, command: .done))
        #expect(try greeting() != before)

        let entry = try #require(try await journal.operations().last)
        let commands = sandbox.requests.count
        let undo = await executor.run(try await plan(.undo(entry.id)), consents: []) { _ in }
        #expect(undo == .ended(.updated, command: .done))
        #expect(try greeting() == before)
        let lock = try JSONSerialization.jsonObject(with: Data(contentsOf: sandbox.url(".agents/.skill-lock.json"))) as? NSDictionary
        #expect(lock == (try JSONSerialization.jsonObject(with: lockBefore) as? NSDictionary))
        #expect(sandbox.requests.count == commands, "an undo starts no program")
    }
}
