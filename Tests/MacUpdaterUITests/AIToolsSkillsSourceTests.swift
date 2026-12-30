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

    @Test func aPluginSkillPointsToItsPluginAndACopiedFolderOffersNoUpdate() async throws {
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
            #expect(entries.first { $0.name == "handmade" }?.explanation.contains("Nie wiem, skąd wziąć nowszą wersję") == true)
            #expect(!Self.text(page).contains("jeszcze nie obsługuję"))
        }
    }

    @Test func theFoldersOfGeminiAndCursorAreOnThePageWithProjectsAndBrokenLinksToldOnce() async throws {
        let fixture = try ClaudeProfileFixture("page-agents")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".gemini/skills/by-hand")
        try Self.skill(fixture, ".agents/skills/review")
        try fixture.link(".gemini/skills/review", to: Self.url(fixture, ".agents/skills/review"))
        try fixture.link(".cursor/skills/review", to: Self.url(fixture, ".agents/skills/review"))
        try fixture.link(".cursor/skills/gone", to: Self.url(fixture, "nowhere"))
        try fixture.link("work/shop/.gemini/skills/lost", to: Self.url(fixture, "work/shop/nowhere"))

        let reading = await Self.source(fixture, projects: [Self.url(fixture, "work/shop")]).read()

        withLanguage(.pl) {
            let page = reading.page()
            let entries = Self.entries(page)
            #expect(entries.map(\.name).sorted() == ["by-hand", "gone", "lost", "review"])
            #expect(entries.first { $0.name == "by-hand" }?.detail == "Gemini CLI")
            #expect(entries.first { $0.name == "by-hand" }?.action == nil)
            #expect(entries.first { $0.name == "review" }?.detail?.contains("Cursor, Gemini CLI") == true)
            #expect(entries.first { $0.name == "gone" }?.explanation.contains("donikąd") == true)
            #expect(!page.notes.contains { $0.contains("gone") || $0.contains("lost") })
            #expect(page.notes.contains { $0.contains("Gemini CLI") && $0.contains("Cursor czyta też") })
            #expect(!Self.text(page).contains("jeszcze nie czytam"))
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

    // MARK: - updates

    private static let cli = AIToolsSkillOrigin.skillsCLI(source: nil, folderHash: "a")
    private static let git = AIToolsSkillOrigin.gitCopy(repository: "/nowhere/repo")

    @Test(arguments: [(cli, nil), (git, nil), (git, .claudeCode)] as [(AIToolsSkillOrigin, AIToolsAgent?)])
    func aSkillWithoutAnObstacleOffersAnUpdateAndClaimsNoNewerVersion(origin: AIToolsSkillOrigin, agent: AIToolsAgent?) {
        withLanguage(.pl) {
            let entry = Self.entry([Self.found(origin, agent)], .unchanged)
            #expect(entry?.action == .change(.update(.skill(name: "review", agent: agent))))
            #expect(entry?.explanation.contains("sprawdzę dopiero, gdy naciśniesz przycisk") == true)
            #expect(entry?.version == nil)
            #expect(entry?.badge?.text == "Bez zmian")
        }
    }

    private struct Refused {
        let skills: [AIToolsSkillsFindings.Found]
        let state: AIToolsSkillLocalState?
        let reason: String
    }

    @Test func aSkillWithAnObstacleOffersNoUpdateAndSaysWhy() {
        let change = AIToolsSkillLocalState.changed([.init(path: "SKILL.md", kind: .changed)])
        let namesake = Self.found(.copiedFolder, .claudeCode, folder: "/nowhere/own")
        let cases: [Refused] = [
            Refused(skills: [Self.found(.copiedFolder, .claudeCode)], state: .noBasis(.noRecord), reason: "Nie wiem, skąd wziąć"),
            Refused(skills: [Self.found(nil, nil)], state: .noBasis(.originUnknown), reason: "Nie wiem, skąd wziąć"),
            Refused(skills: [Self.found(Self.git, .claudeCode)], state: change, reason: "zastąpić te zmiany"),
            Refused(skills: [Self.found(Self.cli, nil)], state: .noBasis(.differsFromRecord), reason: "Bez pewności"),
            Refused(skills: [Self.found(Self.cli, nil)], state: nil, reason: "Bez pewności"),
            Refused(skills: [Self.found(Self.cli, nil, project: "shop")], state: .unchanged, reason: "z projektów"),
            Refused(skills: [Self.found(Self.git, .claudeCode, project: "shop")], state: .unchanged, reason: "z projektów"),
            Refused(skills: [Self.found(Self.cli, .claudeCode)], state: .unchanged, reason: "poza folderem wspólnym"),
            Refused(skills: [Self.found(Self.cli, nil), namesake], state: .unchanged, reason: "pod tą nazwą"),
            Refused(skills: [Self.found(Self.cli, nil), Self.found(Self.cli, .codex, isLink: true)], state: .unchanged, reason: "pod tą nazwą"),
            Refused(skills: [Self.found(Self.cli, nil), Self.found(Self.cli, .cursor, isLink: true)], state: .unchanged, reason: "pod tą nazwą"),
            Refused(skills: [Self.found(Self.cli, nil), Self.found(Self.cli, .geminiCLI, isLink: true)], state: .unchanged, reason: "pod tą nazwą"),
            Refused(skills: [Self.found(Self.git, .cursor)], state: .unchanged, reason: "jeszcze nie wypróbowałam"),
            Refused(skills: [Self.found(Self.git, .codex)], state: .unchanged, reason: "jeszcze nie wypróbowałam"),
            Refused(skills: [Self.found(Self.git, .geminiCLI)], state: .unchanged, reason: "jeszcze nie wypróbowałam"),
        ]
        withLanguage(.pl) {
            for refused in cases {
                let reason = refused.reason
                let entry = Self.entry(refused.skills, refused.state)
                #expect(entry?.action == nil, "\(reason)")
                #expect(entry?.explanation.contains(reason) == true, "\(reason)")
                #expect(entry?.explanation.contains("naciśniesz") == false, "\(reason)")
            }
        }
    }

    @Test func aSkillThatAProjectHoldsNamesTheGlobalPlaceAndOffersNoUpdate() {
        let cases: [(skills: [AIToolsSkillsFindings.Found], item: AIToolsItem)] = [
            ([Self.found(Self.git, nil, project: "shop"), Self.found(Self.git, .claudeCode, isLink: true)], .skill(name: "review", agent: .claudeCode)),
            ([Self.found(Self.git, nil, project: "shop"), Self.found(Self.git, .claudeCode, isLink: true, name: "bar")], .skill(name: "bar", agent: .claudeCode)),
            ([Self.found(Self.git, nil, isLink: true, name: "foo"), Self.found(Self.git, .claudeCode, name: "bar")], .skill(name: "foo", agent: nil)),
        ]
        withLanguage(.pl) {
            for (skills, item) in cases {
                guard case .skill(let name, _) = item else { continue }
                let entry = Self.entry(skills, .unchanged)
                #expect(entry?.item == item)
                #expect(entry?.name == name)
                if skills.contains(where: { $0.project != nil }) {
                    #expect(entry?.action == nil)
                    #expect(entry?.explanation.contains("z projektów") == true)
                }
            }
        }
    }

    @Test func twoCursorSkillsOfOneNameHaveNoItem() {
        let entries = Self.entries(AIToolsSkillsText.page(for: AIToolsSkillsFindings(skills: [
            Self.found(.copiedFolder, .cursor, folder: "/nowhere/first/review"),
            Self.found(.copiedFolder, .cursor, folder: "/nowhere/second/review"),
        ])))

        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.item == nil && $0.action == nil })
    }

    @Test func aProjectFolderThatIsNotThereIsSaidOnceAndNotTakenForABrokenLink() async throws {
        let fixture = try ClaudeProfileFixture("page-gone")
        defer { fixture.tearDown() }

        let reading = await Self.source(fixture, projects: [Self.url(fixture, "work/gone")]).read()

        withLanguage(.pl) {
            let notes = reading.page().notes.filter { $0.contains("gone") }
            #expect(notes.count == 1)
            #expect(notes.first?.contains("Nie znalazłam") == true)
            #expect(!Self.text(reading.page()).contains("donikąd"))
        }
    }

    @Test func aProjectFolderThatLeadsIntoAProtectedPlaceIsToldAndNotRead() async throws {
        let fixture = try ClaudeProfileFixture("page-protected")
        defer { fixture.tearDown() }
        try Self.skill(fixture, "Documents/work/.claude/skills/secret")
        try fixture.link("work", to: Self.url(fixture, "Documents/work"))

        let reading = await Self.source(fixture, projects: [Self.url(fixture, "work")]).read()

        withLanguage(.pl) {
            #expect(Self.entries(reading.page()).isEmpty)
            #expect(reading.page().notes.contains { $0.contains("work") && $0.contains("chronion") })
        }
    }

    @Test func aProjectFolderThatCannotBeFollowedIsNotCalledProtected() async throws {
        let fixture = try ClaudeProfileFixture("page-loop")
        defer { fixture.tearDown() }
        try fixture.link("loop", to: Self.url(fixture, "loop"))
        try Self.skill(fixture, "closed/app/.claude/skills/hidden")
        let closed = Self.url(fixture, "closed").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed) }

        let projects = [Self.url(fixture, "loop"), Self.url(fixture, "closed/app")]
        let reading = await Self.source(fixture, projects: projects).read()

        withLanguage(.pl) {
            let notes = reading.page().notes
            #expect(notes.contains { $0.contains("loop") && $0.contains("Nie da się tego przeczytać") })
            #expect(notes.contains { $0.contains("app") && $0.contains("nie pozwala") })
            #expect(!notes.contains { $0.contains("chronion") })
        }
    }

    @Test func twoProjectsOfOneNameAreToldApart() async throws {
        let fixture = try ClaudeProfileFixture("page-twins")
        defer { fixture.tearDown() }
        for parent in ["a", "b"] {
            try fixture.link("\(parent)/shop/.claude/skills/lost", to: Self.url(fixture, "\(parent)/shop/nowhere"))
            try fixture.write("{ ", to: "\(parent)/shop/skills-lock.json")
        }

        let projects = [Self.url(fixture, "a/shop"), Self.url(fixture, "b/shop")]
        let reading = await Self.source(fixture, projects: projects).read()

        withLanguage(.pl) {
            let page = reading.page()
            let entries = Self.entries(page)
            #expect(Set(entries.map(\.id)).count == 2)
            #expect(Set(entries.compactMap(\.detail)).count == 2)
            #expect(page.notes.filter { $0.contains("a/shop") }.count == 1)
            #expect(page.notes.filter { $0.contains("b/shop") }.count == 1)
        }
    }

    @Test func theSameNameInAProjectStopsNoUpdate() {
        let project = Self.found(.copiedFolder, .claudeCode, folder: "/nowhere/shop/review", project: "shop")

        let entry = Self.entry([Self.found(Self.cli, nil), project], .unchanged)

        #expect(entry?.action == .change(.update(.skill(name: "review", agent: nil))))
    }

    @Test func theLastUpdateCanBeTakenBackOrThePageSaysWhyNot() {
        let item = AIToolsItem.skill(name: "review", agent: nil)
        let operation = UUID()
        let broken = AIToolsSkillLocalState.noBasis(.differsFromRecord)
        let offered = Self.entry([Self.found(Self.cli, nil)], broken, undos: [item: .offered(operation: operation)])
        #expect(offered?.action == nil)
        #expect(offered?.secondAction == .change(.undo(operation)))

        withLanguage(.pl) {
            let blocks: [AIToolsChangeBlock] = [.copyGone, .copyDamaged, .resultUnknown, .editedLater, .newerOperation, .permissionsChanged, .unreadable]
            let sentences = blocks.map { block in
                let entry = Self.entry([Self.found(Self.cli, nil)], .unchanged, undos: [item: .blocked(block)])
                #expect(entry?.secondAction == nil)
                return entry?.explanation ?? ""
            }
            #expect(Set(sentences).count == blocks.count)
            #expect(sentences.allSatisfy { $0.contains("cofn") })
        }
    }

    @Test func theUndoStateIsAskedForTheSkillsOfThePageAlone() async throws {
        let fixture = try ClaudeProfileFixture("page-undo")
        defer { fixture.tearDown() }
        try Self.skill(fixture, ".agents/skills/placed")
        try Self.skill(fixture, "work/shop/.claude/skills/deploy")
        let operation = UUID()
        var source = Self.source(fixture, projects: [Self.url(fixture, "work/shop")])
        source.undos = { items in Dictionary(uniqueKeysWithValues: items.map { ($0, .offered(operation: operation)) }) }

        let entries = Self.entries(await source.read().page())

        #expect(entries.first { $0.name == "placed" }?.secondAction == .change(.undo(operation)))
        #expect(entries.contains { $0.name == "deploy" && $0.secondAction == nil })
    }

    @Test func aSkillThatABrokenUpdateRemovedIsListedWithItsUndo() {
        let (gone, blocked) = (AIToolsItem.skill(name: "gone", agent: nil), AIToolsItem.skill(name: "lost", agent: nil))
        let operation = UUID()
        let findings = AIToolsSkillsFindings(
            skills: [Self.found(Self.cli, nil)], undos: [gone: .offered(operation: operation), blocked: .blocked(.copyGone)]
        )
        withLanguage(.pl) {
            let entries = Self.entries(AIToolsSkillsText.page(for: findings))
            #expect(entries.map(\.name) == ["gone", "review"])
            let entry = entries.first { $0.name == "gone" }
            #expect(entry?.action == nil)
            #expect(entry?.secondAction == .change(.undo(operation)))
            #expect(entry?.badge?.text == "Brakuje")
            #expect(entry?.explanation.contains("przywrócić") == true)
        }
    }

    // MARK: - helpers

    private static func found(
        _ origin: AIToolsSkillOrigin?, _ agent: AIToolsAgent?, folder: String = "/nowhere/review",
        isLink: Bool = false, project: String? = nil, name: String = "review"
    ) -> AIToolsSkillsFindings.Found {
        .init(
            skill: AIToolsSkill(name: name, agent: agent, origin: origin, folder: folder, isLink: isLink),
            project: project.map { URL(filePath: "/nowhere/\($0)", directoryHint: .isDirectory) }
        )
    }

    /// The entry of the skill in `/nowhere/review`, which every other sample stands beside.
    private static func entry(
        _ skills: [AIToolsSkillsFindings.Found], _ state: AIToolsSkillLocalState?, undos: [AIToolsItem: AIToolsSkillUndo] = [:]
    ) -> AIToolsSourceEntry? {
        var findings = AIToolsSkillsFindings(skills: skills, undos: undos)
        findings.states["/nowhere/review"] = state
        return entries(AIToolsSkillsText.page(for: findings)).first { $0.badge?.text != tr("Niesprawdzony") || skills.count == 1 }
    }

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
