import Testing
@testable import MacUpdaterCore
@testable import WegaMacUpdater

@Suite("The page of Codex plugins")
struct AIToolsCodexSourceTests {
    @Test func aPluginThatIsOnlyAvailableOrHasNoFilesIsNotCountedAsInstalled() {
        let page = page(
            [plugin("kept"), plugin("synced", state: .remote), plugin("gone", state: .notDownloaded)],
            available: [identity("offered")]
        )

        #expect(page.summary == "1 plugin")
        #expect(page.groups.map(\.id) == ["installed", "remote", "missing", "available"])
        #expect(page.groups.map { $0.entries.map(\.name) } == [["kept"], ["synced"], ["gone"], ["offered"]])
        let ids = page.groups.flatMap(\.entries).map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(page.groups.last?.entries.first?.item == nil)
    }

    @Test func aNewerCopyOffersNoActionAndRaisesNoCount() throws {
        let page = page([plugin("tool", comparison: .newer, offered: "2.0.0")])

        let entry = try #require(page.groups.first?.entries.first)
        #expect(entry.action == nil)
        #expect(entry.badge?.text == "Nowsza w katalogu")
        #expect(entry.explanation.contains("Masz 1.0.0, a w katalogu jest 2.0.0."))
        #expect(entry.explanation.contains("Codex"))
        #expect(page.summary == "1 plugin")
        #expect(page.notes.contains { $0.hasPrefix("Pluginy aktualizuje sam Codex.") })
    }

    @Test func aPluginTheClientManagesIsMarked() throws {
        let page = page([plugin("tool", isClientManaged: true)])

        #expect(try #require(page.groups.first?.entries.first).badge?.text == "Zarządza Codex")
    }

    @Test func theMissingSkillsOfSyncedPluginsAreSaidOnlyWhenThereAreSuchPlugins() {
        func mentionsSkills(_ page: AIToolsSourcePage) -> Bool {
            page.notes.contains { $0.contains("skilli") }
        }

        #expect(mentionsSkills(page([plugin("synced", state: .remote)])))
        #expect(!mentionsSkills(page([plugin("kept")])))
    }

    @Test(arguments: [AIToolsCodexPluginOutcome.notFound, .failed(.noPermission), .failed(.damagedData)])
    func aPageWithoutAReadingListsNothingAndShowsNoPath(outcome: AIToolsCodexPluginOutcome) {
        let page = AIToolsCodexText.page(outcome)

        #expect(page.groups.isEmpty)
        #expect(!([page.summary] + page.notes).contains { $0.contains("/") || $0.contains("~") })
    }

    private func page(
        _ plugins: [AIToolsCodexPlugin], available: [AIToolsPluginIdentity] = []
    ) -> AIToolsSourcePage {
        AIToolsCodexText.page(.result(AIToolsCodexPlugins(plugins: plugins, available: available, unreadableKeyCount: 0)))
    }

    private func identity(_ name: String) -> AIToolsPluginIdentity {
        AIToolsPluginIdentity(key: "\(name)@market", scope: .user)!
    }

    private func plugin(
        _ name: String, state: AIToolsCodexPluginState = .installed, isClientManaged: Bool = false,
        comparison: AIToolsComparison = .equal, offered: String = "1.0.0"
    ) -> AIToolsCodexPlugin {
        AIToolsCodexPlugin(
            identity: identity(name),
            state: state,
            installedVersion: state == .notDownloaded ? nil : "1.0.0",
            isEnabled: state == .remote ? nil : true,
            isClientManaged: isClientManaged,
            comparison: comparison,
            evidence: AIToolsEvidence(source: .pluginManifest, offered: .version(offered), catalogDate: nil, comparedBy: .version),
            activeDirectory: nil
        )
    }
}
