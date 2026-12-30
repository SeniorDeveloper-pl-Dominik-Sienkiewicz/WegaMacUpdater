import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Rules of AI items") @MainActor
struct AIToolsRuleTests {
    private let skill = AIToolsItem.skill(name: "review", agent: .codex)
    private let model = AIToolsItem.model(name: "llama3:latest")
    private let revision = "0123456789abcdef0123456789abcdef01234567"

    @Test(arguments: [
        (AIToolsItem.plugin(AIToolsPluginIdentity(key: "kit@market", scope: .user)!, of: .claudeCode),
         "Plugin · Claude Code", "kit"),
        (.skill(name: "review", agent: nil), "Skill · wspólny folder", "review"),
        (.agentCLI(.geminiCLI), "Polecenie · Gemini CLI", "Gemini CLI"),
        (.mcpServer(name: "docs", agent: .codex, scope: .user), "Serwer MCP · Codex", "docs"),
        (.editorExtension(id: "pub.tool", editor: .vsCode, profile: "secret-profile"), "Rozszerzenie · VS Code", "pub.tool"),
        (.model(name: "llama3:latest"), "Model · Ollama", "llama3:latest"),
    ])
    func eachKindNamesItsSource(item: AIToolsItem, source: String, name: String) {
        let entry = UpdatePolicyEntry(key: item.key, displayName: "stored", policy: .ignored)
        #expect(RuleSubject.source(item.key) == source)
        #expect(AIToolsRuleText.listed(entry).displayName == name)
    }

    @Test func onlyWhatWegaCanUpdateFromAPageHasARuleMenuThere() {
        let model = AIToolsItem.model(name: "llama3.2:3b")
        func entry(_ action: AIToolsSourceAction?) -> AIToolsSourceEntry {
            AIToolsSourceEntry(id: "a", name: "a", explanation: "", action: action, item: model)
        }
        #expect(entry(.change(.update(model))).ruledItem == model)
        #expect(entry(.change(.undo(UUID()))).ruledItem == nil)
        #expect(entry(nil).ruledItem == nil)
    }

    @Test func aDamagedKeyGetsTheNeutralLabelAndKeepsItsStoredName() {
        let entry = UpdatePolicyEntry(key: "ai:future:thing", displayName: "stored", policy: .ignored)
        #expect(RuleSubject.source(entry.key) == "Narzędzia AI")
        #expect(AIToolsRuleText.listed(entry).displayName == "stored")
    }

    @Test func anExactPinIsNeverDescribedAsALimit() {
        let exact = "Trzyma dokładnie %@. Inne wydania ukrywa do usunięcia reguły."
        func words(_ item: AIToolsItem, _ version: String, _ holds: Bool?) -> String {
            AIToolsRuleText.description(of: .init(key: item.key, displayName: "x",
                                                  policy: .pinned(version: version), holdsExactVersion: holds))
        }
        #expect(words(skill, "1.2", true) == trf(exact, "1.2"))
        #expect(words(skill, revision, nil) == trf(exact, "0123456789ab"))
        #expect(words(model, "sha256:" + String(repeating: "a", count: 64), nil) == trf(exact, "aaaaaaaaaaaa"))
        #expect(words(skill, "1.2", nil) == trf("Ukrywa wersje nowsze niż %@ do usunięcia reguły", "1.2"))
    }

    @Test func rulesOfAppsReadAsBefore() {
        let pin = UpdatePolicyEntry(key: "c:zoom", displayName: "Zoom", policy: .pinned(version: "5"))
        let catalog = RuleCatalog(packages: [], manual: [])
        #expect(AIToolsRuleText.description(of: pin) == trf("Ukrywa wersje nowsze niż %@ do usunięcia reguły", "5"))
        #expect(AIToolsRuleText.listed(pin).displayName == "Zoom")
        #expect(RuleSubject.source(pin.key) == "Homebrew · cask")
        #expect(PolicyRulesList.effect(of: pin, catalog: catalog) == tr("Ta reguła nie ukrywa teraz żadnej aktualizacji."))
    }

    @Test func theListNeverClaimsWhatAnAIRuleHides() {
        let entry = UpdatePolicyEntry(key: skill.key, displayName: "review", policy: .ignored)
        #expect(PolicyRulesList.effect(of: entry, catalog: RuleCatalog(packages: [], manual: []))
            == AIToolsRuleText.automaticUpdatesNote)
    }

    @Test func aVersionOffersALimitAndAnExactPin() {
        let choices = AIToolsRuleChoice.available(
            for: skill, installed: .init(version: "1.0", gitCommitSha: nil), offered: .version("2.0"))
        #expect(choices == [.ignore, .skip("2.0"), .pin("1.0", exact: false), .pin("1.0", exact: true)])
    }

    @Test func aRevisionOrADigestOffersOnlyTheExactPin() {
        let digest = String(repeating: "b", count: 64)
        #expect(AIToolsRuleChoice.available(
            for: skill, installed: .init(version: nil, gitCommitSha: revision), offered: nil)
            == [.ignore, .pin(revision, exact: true)])
        #expect(AIToolsRuleChoice.available(
            for: model, installed: .init(version: digest, gitCommitSha: nil), offered: nil)
            == [.ignore, .pin(digest, exact: true)])
    }

    @Test func whatIsInstalledIsNeverOfferedToSkipAndNothingInstalledCannotBePinned() {
        #expect(AIToolsRuleChoice.available(
            for: skill, installed: .init(version: "1.0", gitCommitSha: nil), offered: .version("1.0"))
            == [.ignore, .pin("1.0", exact: false), .pin("1.0", exact: true)])
        #expect(AIToolsRuleChoice.available(
            for: skill, installed: .init(version: nil, gitCommitSha: nil), offered: nil) == [.ignore])
    }

    @Test func anExactPinIsSavedAsExactAndUndoTakesItBack() {
        let harness = makeScanStoreRuntimeHarness(runner: ScanStoreRuntimeProcessRunner { _ in
            throw CancellationError()
        })
        let store = harness.store
        let item = AIToolsItem.skill(name: "undo-\(UUID().uuidString)", agent: nil)
        defer { store.policyStore.remove(key: item.key) }

        store.applyAIToolsRule(.pin("1.0", exact: true), to: item)
        #expect(store.policyStore.entries[item.key] == UpdatePolicyEntry(
            key: item.key, displayName: AIToolsRuleText.name(of: item),
            policy: .pinned(version: "1.0"), holdsExactVersion: true))
        #expect(store.ruleUndo?.key == item.key)

        store.undoRuleChange()
        #expect(store.policyStore.entries[item.key] == nil)
    }

    @Test func aBrokenRuleIsSaidAndAKeptOneIsNot() {
        #expect(AIToolsRuleText.standing(.broken(installed: .revision(revision)))
            == trf("Mimo Twojej reguły masz teraz %@. Zmieniło się to poza Wegą.", "0123456789ab"))
        #expect(AIToolsRuleText.standing(.notEstablished) == tr("Nie umiem sprawdzić, czy ta reguła się trzyma."))
        #expect(AIToolsRuleText.standing(.kept) == nil)
    }
}
