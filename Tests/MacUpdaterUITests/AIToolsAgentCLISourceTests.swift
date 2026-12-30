import Foundation
import MacUpdaterCore
import Synchronization
import Testing
@testable import WegaMacUpdater

@Suite("AI Tools page of the agent commands")
struct AIToolsAgentCLISourceTests {
    private static let prefix = "/fixture/secret-home/npm"

    private static func copy(
        _ owner: AgentCLIOwner, at place: String, active: Bool = false, version: String? = "0.150.0"
    ) -> AgentCLIInstall {
        AgentCLIInstall(
            agent: .codex, commandPath: "/fixture/secret-home/\(place)/codex",
            realPath: "/fixture/secret-home/\(place)/lib/node_modules/@openai/codex/bin/codex.js",
            version: version, owner: owner, isActive: active
        )
    }

    private static let npm = copy(.npm(prefix: prefix), at: "npm", active: true)
    private static let vendor = copy(.vendorInstaller, at: "vendor")

    private static func scan(_ installs: [AgentCLIInstall], unknown: Set<AIToolsAgent> = []) -> AgentCLIScan {
        AgentCLIScan(installs: installs, agentsWithUnknownActive: unknown)
    }

    private static func page(
        _ scan: AgentCLIScan, vendorPage: URL? = nil, npmPrefix: String? = prefix
    ) async -> AIToolsSourcePage {
        await AIToolsAgentCLISource(
            scan: { scan }, checkedNpmPrefix: { npmPrefix }, vendorPage: { _ in vendorPage }
        ).read().page()
    }

    private static func words(_ page: AIToolsSourcePage) -> [String] {
        [page.summary] + page.notes + page.groups.flatMap { group in
            [group.title ?? ""] + group.entries.flatMap { entry in
                [entry.name, entry.detail ?? "", entry.explanation, entry.badge?.text ?? "", entry.version ?? ""]
                    + entry.rows.flatMap { [$0.label, $0.value] }
            }
        }
    }

    @Test
    func aLinkedCopyLeadsToTheRowOfUpdatesAndKeepsNoRuleOfItsOwn() async throws {
        let entry = try #require(await Self.page(Self.scan([Self.npm])).groups.first?.entries.first)

        #expect(entry.action == .showUpdate(key: UpdatePlanner.key(name: "@openai/codex", kind: .npm)))
        #expect(entry.item == nil)
        #expect(entry.version == "0.150.0")
    }

    @Test
    func aVendorCopyOffersTheDocumentationOnlyWithACheckedAddress() async throws {
        let address = try #require(URL(string: "https://example.invalid/docs"))
        let with = await Self.page(Self.scan([Self.vendor]), vendorPage: address)
        let without = await Self.page(Self.scan([Self.vendor]))

        #expect(with.groups.first?.entries.first?.action == .openPage(address))
        #expect(without.groups.first?.entries.first?.action == nil)
    }

    @Test(arguments: [
        (AIToolsAgent.claudeCode,
         "Według producenta taka instalacja domyślnie sama aktualizuje się w tle. Ja jej nie zmieniam."),
        (.codex, "Według producenta zaktualizuje ją ponowne uruchomienie jego instalatora. Ja go nie uruchamiam."),
    ])
    func aVendorCopySaysWhatTheVendorDocuments(agent: AIToolsAgent, sentence: String) async throws {
        let install = AgentCLIInstall(
            agent: agent, commandPath: "/fixture/command", realPath: "/fixture/real",
            version: "1.0.0", owner: .vendorInstaller, isActive: true
        )
        let entry = try #require(await Self.page(Self.scan([install])).groups.first?.entries.first)

        #expect(entry.explanation.hasSuffix(tr(sentence)))
    }

    @Test
    func aCopyOfAnotherNpmHasNoAction() async {
        let page = await Self.page(Self.scan([Self.npm]), npmPrefix: "/fixture/elsewhere")

        #expect(page.groups.first?.entries.first?.action == nil)
    }

    @Test
    func severalCopiesAreToldApartAndNoPathIsShown() async {
        let page = await Self.page(Self.scan([Self.npm, Self.vendor]))
        let entries = page.groups.flatMap(\.entries)

        #expect(entries.count == 2)
        #expect(Set(entries.map(\.id)).count == 2)
        #expect(entries.map { $0.badge?.text } == [tr("Ta działa"), nil])
        #expect(page.notes == [trf("%@: na tym Macu są %@.", "Codex", trp("%@ kopii", 2))])
        #expect(!Self.words(page).contains { $0.contains("secret-home") || $0.contains("/fixture") })
    }

    @Test
    func anUnknownActiveCopyIsSaidAndNoneIsMarked() async {
        let copy = Self.copy(.vendorInstaller, at: "vendor")
        let page = await Self.page(Self.scan([copy], unknown: [.codex]))

        #expect(page.notes == [trf("%@: nie udało mi się ustalić, która kopia działa w Terminalu.", "Codex")])
        #expect(page.groups.first?.entries.first?.badge == nil)
    }

    @Test
    func anotherActiveCopyThanAtThePreviousReadIsSaid() async {
        let scans = Mutex([
            Self.scan([Self.npm]),
            Self.scan([Self.copy(.vendorInstaller, at: "vendor", active: true)]),
        ])
        let source = AIToolsAgentCLISource(
            scan: { scans.withLock { $0.removeFirst() } }, checkedNpmPrefix: { Self.prefix }
        )

        #expect(await source.read().page().notes.isEmpty)
        #expect(await source.read().page().notes == [
            trf("%@: od poprzedniego sprawdzenia w Terminalu działa inna kopia.", "Codex"),
        ])
    }
}
