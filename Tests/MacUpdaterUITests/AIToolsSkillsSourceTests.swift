import Foundation
import Testing
import MacUpdaterCore
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("The page of skills")
struct AIToolsSkillsSourceTests {
    @Test func linksToOneFolderAreOneEntryAndAnIndependentCopyIsMarkedButNotMerged() async throws {
        let fixture = try ClaudeProfileFixture("page-links")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".agents/skills/review")
        try fixture.link(".claude/skills/review", to: Self.url(fixture, ".agents/skills/review"))
        try fixture.link(".codex/skills/review", to: Self.url(fixture, ".agents/skills/review"))
        try Self.skill(fixture, "work/shop/.claude/skills/review")
        let project = Self.url(fixture, "work/shop")

        let reading = await Self.source(fixture, projects: [project]).read()

        withLanguage(.pl) {
            let entries = Self.entries(reading.page())
            #expect(entries.map(\.name) == ["review", "review"])
            #expect(Set(entries.map(\.id)).count == 2)
            let shared = entries.first { $0.explanation.contains("folderze wspólnym, który czytają też Codex, Gemini CLI i Cursor") }
            #expect(shared?.detail?.contains("Claude Code, Codex") == true)
            #expect(shared?.explanation.contains("dotyczy każdego agenta") == true)
            let copy = entries.first { $0.id != shared?.id }
            #expect(copy?.explanation.contains("shop") == true)
            #expect(entries.allSatisfy { $0.detail?.contains("możliwy duplikat") == true })
        }
    }

    @Test func noPathOfThisMacAppearsAnywhereOnThePage() async throws {
        let fixture = try ClaudeProfileFixture("page-paths")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".agents/skills/placed")
        try Self.skill(fixture, ".claude/skills/handmade")
        try Self.skill(fixture, ".claude/skills/cloned")
        try fixture.write("", to: ".claude/skills/cloned/.git/HEAD")
        try fixture.link(".claude/skills/gone", to: Self.url(fixture, "nowhere"))
        try fixture.write("{ ", to: ".agents/.skill-lock.json")
        try Self.skill(fixture, "work/secret-client/.claude/skills/deploy")

        let reading = await Self.source(fixture, projects: [Self.url(fixture, "work/secret-client")]).read()

        for language in [AppLanguage.pl, .en] {
            withLanguage(language) {
                let text = Self.text(reading.page())
                #expect(!text.contains(fixture.home.path))
                #expect(!text.contains("work/"))
                #expect(!text.contains("~/"))
                #expect(!text.contains(".claude/"))
            }
        }
    }

    @Test func linksThatGiveNoSkillSayWhyAndOfferNothing() async throws {
        let fixture = try ClaudeProfileFixture("page-broken")
        defer { fixture.tearDown() }
        try fixture.link(".claude/skills/gone", to: Self.url(fixture, "nowhere"))
        try fixture.link(".claude/skills/loop", to: Self.url(fixture, ".claude/skills/loop"))
        try fixture.link(".codex/skills/away", to: URL(filePath: "/usr/share"))

        let reading = await Self.source(fixture).read()

        withLanguage(.pl) {
            let page = reading.page()
            let entries = Self.entries(page)
            #expect(entries.map(\.name).sorted() == ["away", "gone", "loop"])
            #expect(entries.allSatisfy { $0.action == nil && $0.item == nil })
            let words = Dictionary(uniqueKeysWithValues: entries.map { ($0.name, $0.explanation) })
            #expect(words["gone"]?.contains("donikąd") == true)
            #expect(words["loop"]?.contains("w kółko") == true)
            #expect(words["away"]?.contains("poza foldery") == true)
            // Each link is told once, not again as a note.
            let repeated = page.notes.filter { note in ["gone", "loop", "away"].contains { note.contains($0) } }
            #expect(repeated.isEmpty)
        }
    }

    @Test func aPluginSkillPointsToItsPluginAndUpdatingIsExplainedOnce() async throws {
        let fixture = try ClaudeProfileFixture("page-plugin")
        defer { fixture.tearDown() }
        let install = ".claude/plugins/cache/tools/formatter/1.0.0"
        try Self.skill(fixture, "\(install)/skills/format")
        try fixture.write(#"""
        { "version": 2, "plugins": { "formatter@tools": [
          { "scope": "user", "installPath": "\#(Self.url(fixture, install).path)" }] } }
        """#, to: ".claude/plugins/installed_plugins.json")
        try Self.skill(fixture, ".claude/skills/handmade")

        let reading = await Self.source(fixture).read()

        let formatter = try #require(AIToolsPluginIdentity(key: "formatter@tools", scope: .user))
        withLanguage(.pl) {
            let page = reading.page()
            let entries = Self.entries(page)
            #expect(entries.first { $0.name == "format" }?.action == .showPlugin(formatter))
            #expect(entries.first { $0.name == "handmade" }?.action == nil)
            #expect(entries.first { $0.name == "format" }?.explanation.contains("formatter@tools") == true)
            let told: [String] = page.notes.filter { $0.contains("Aktualizowania skilli") }
            #expect(told.count == 1)
            let onRows: [AIToolsSourceEntry] = entries.filter { $0.explanation.contains("Aktualizowania skilli") }
            #expect(onRows.isEmpty)
        }
    }

    @Test func aSkillOfACodexPluginOffersNoPluginOfClaudeCode() throws {
        let plugin = try #require(AIToolsPluginIdentity(key: "review@market", scope: .user))
        let skill = AIToolsSkill(name: "check", agent: .codex, origin: .plugin(plugin), folder: "/nowhere/check", isLink: false)

        let entry = Self.entries(AIToolsSkillsText.page(for: AIToolsSkillsFindings(skills: [.init(skill: skill)]))).first

        #expect(entry?.name == "check")
        #expect(entry?.action == nil)
    }

    @Test func aLockThatCannotBeReadIsANote() async throws {
        let fixture = try ClaudeProfileFixture("page-lock")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".agents/skills/placed")
        try fixture.write("{ ", to: ".agents/.skill-lock.json")

        let reading = await Self.source(fixture).read()

        withLanguage(.pl) {
            let page = reading.page()
            #expect(page.notes.contains { $0.contains("Skills CLI") && $0.contains("formacie") })
            #expect(Self.entries(page).first?.explanation.contains("Nie umiem ustalić, skąd pochodzi") == true)
        }
    }

    @Test func aDifferingInstallRecordIsNeverCalledAChange() throws {
        let skill = AIToolsSkill(name: "review", agent: nil, origin: .skillsCLI(source: nil, folderHash: "a"),
                                 folder: "/nowhere/review", isLink: false)
        let findings = AIToolsSkillsFindings(skills: [.init(skill: skill)],
                                             states: ["/nowhere/review": .noBasis(.differsFromRecord)])

        withLanguage(.pl) {
            let entry = Self.entries(AIToolsSkillsText.page(for: findings)).first
            #expect(entry?.badge?.text == "Nie wiem")
            #expect(entry?.explanation.contains("nie umiem powiedzieć") == true)
        }
    }

    @Test func aChangedSkillListsItsFilesByNameWithinTheSkill() throws {
        let skill = AIToolsSkill(name: "review", agent: .claudeCode, origin: .gitCopy(repository: "/nowhere/repo"),
                                 folder: "/nowhere/repo/review", isLink: false)
        let findings = AIToolsSkillsFindings(skills: [.init(skill: skill)], states: [
            "/nowhere/repo/review": .changed([.init(path: "SKILL.md", kind: .changed),
                                              .init(path: "extra/notes.md", kind: .added)]),
        ])

        withLanguage(.pl) {
            let entry = Self.entries(AIToolsSkillsText.page(for: findings)).first
            #expect(entry?.badge?.text == "Zmieniony")
            let values: [String] = entry?.rows.map(\.value) ?? []
            #expect(values.contains("SKILL.md"))
            #expect(values.contains("extra/notes.md"))
            let shown: String = entry.map { Self.text($0) } ?? "/nowhere"
            #expect(!shown.contains("/nowhere"))
        }
    }

    @Test func everyReasonForNoBasisAndEveryOriginHasItsOwnWordsInBothLanguages() throws {
        let plugin = try #require(AIToolsPluginIdentity(key: "formatter@tools", scope: .user))
        let origins: [AIToolsSkillOrigin?] = [
            nil, .skillsCLI(source: nil, folderHash: nil), .plugin(plugin),
            .gitCopy(repository: "/nowhere"), .copiedFolder,
        ]
        let groups: [() -> [String]] = [
            { AIToolsSkillNoBasis.allCases.map { AIToolsSkillsText.words(for: .noBasis($0), of: nil) } },
            { origins.map { AIToolsSkillsText.words(for: $0) } },
        ]

        for group in groups {
            let polish: [String] = withLanguage(.pl) { group() }
            let english: [String] = withLanguage(.en) { group() }
            #expect(Set(polish).count == polish.count)
            #expect(Set(english).count == english.count)
            let untranslated = zip(polish, english).filter { pair in pair.0.isEmpty || pair.0 == pair.1 }
            #expect(untranslated.isEmpty)
        }
    }

    // MARK: - helpers

    private static func source(_ fixture: ClaudeProfileFixture, projects: [URL] = []) -> AIToolsSkillsSource {
        AIToolsSkillsSource(home: fixture.home, projectFolders: { projects }, git: { nil })
    }

    private static func entries(_ page: AIToolsSourcePage) -> [AIToolsSourceEntry] {
        page.groups.flatMap(\.entries)
    }

    private static func text(_ entry: AIToolsSourceEntry) -> String {
        ([entry.name, entry.detail, entry.badge?.text, entry.version, entry.explanation].compactMap { $0 }
            + entry.rows.flatMap { [$0.label, $0.value] }).joined(separator: "\n")
    }

    private static func text(_ page: AIToolsSourcePage) -> String {
        ([page.summary] + page.notes + page.groups.compactMap(\.title) + entries(page).map(text))
            .joined(separator: "\n")
    }

    private static func url(_ fixture: ClaudeProfileFixture, _ path: String) -> URL {
        fixture.home.appendingPathComponent(path)
    }

    private static func skill(_ fixture: ClaudeProfileFixture, _ path: String) throws {
        try fixture.write("---\nname: sample\n---\n", to: "\(path)/SKILL.md")
    }
}
