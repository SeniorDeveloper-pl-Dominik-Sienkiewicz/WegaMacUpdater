import Foundation
import Synchronization
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("The words behind an update of a Claude Code plugin")
struct ClaudePluginPreviewTextTests {
    @Test func theAuthorsWordsAndTheFileTextsOfBothFoldersAreJoinedOffTheMainActor() async throws {
        let profile = try Profile()
        defer { profile.tearDown() }
        let plan = try #require(try await profile.plan())
        let asked = Asked()

        let text = await profile.preview(asked: asked).onMainActor(plan)

        #expect(text == AIToolsPreviewText(
            release: .described("## 1.1.0\n- better", isCut: false), files: [Asked.file], isComplete: true
        ))
        #expect(asked.folders == [[
            profile.fixture.home.appending(path: Profile.install).path,
            profile.fixture.home.appending(path: Profile.source).path,
        ]])
        #expect(asked.ranOnMainThread == false)
    }

    @Test func anIncompleteListOfFilesAndContentTheEntryBringsStayIncomplete() async throws {
        let profile = try Profile()
        defer { profile.tearDown() }
        let plan = try #require(try await profile.plan())

        #expect(await profile.preview(isComplete: false).text(for: plan)?.isComplete == false)

        try profile.writeEntry(#""source": "./plugins/formatter", "hooks": { "Stop": [] }"#)
        let withHooks = try #require(try await profile.plan())
        #expect(await profile.preview().text(for: withHooks)?.isComplete == false)
    }

    @Test func thereIsNoTextWhenTheNewContentIsNotOnThisMac() async throws {
        let profile = try Profile()
        defer { profile.tearDown() }
        try profile.writeEntry(#""version": "1.1.0", "source": { "source": "url", "url": "https://example.com/a.git" }"#)
        let plan = try #require(try await profile.plan())

        #expect(await profile.preview().text(for: plan) == nil)
    }

    @Test func thereIsNoTextOnceTheFoldersNoLongerGiveWhatThePlanSays() async throws {
        let changes: [(name: String, make: (Profile) throws -> Void)] = [
            ("another installed version", { try $0.writeInstall(version: "1.0.5") }),
            ("another new version", { try $0.writeManifest(in: Profile.source, version: "1.2.0") }),
            ("other new files", { try $0.fixture.write("x", to: "\(Profile.source)/skills/more/SKILL.md") }),
            ("no install", { try $0.fixture.remove(".claude/plugins/installed_plugins.json") }),
        ]
        for change in changes {
            let profile = try Profile()
            defer { profile.tearDown() }
            let plan = try #require(try await profile.plan())
            try change.make(profile)

            #expect(await profile.preview().text(for: plan) == nil, "\(change.name)")
        }
    }

    @Test func aClosedPreviewReadsNoFolder() async throws {
        let profile = try Profile()
        defer { profile.tearDown() }
        let plan = try #require(try await profile.plan())
        let asked = Asked()
        let preview = profile.preview(asked: asked)

        let text = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await preview.text(for: plan)
        }.value

        #expect(text == nil)
        #expect(asked.folders.isEmpty)
    }

    private final class Asked: Sendable {
        static let file = AIToolsFileText(name: "skills/format/SKILL.md", kind: .changed, content: .notText)

        private let state = Mutex<(folders: [[String]], onMain: Bool?)>(([], nil))

        var folders: [[String]] { state.withLock { $0.folders } }
        var ranOnMainThread: Bool? { state.withLock { $0.onMain } }

        func record(_ folders: [String]) {
            let onMain = pthread_main_np() != 0
            state.withLock { $0 = ($0.folders + [folders], onMain) }
        }
    }

    /// `formatter` installed at 1.0.0, whose catalog folder offers 1.1.0.
    private struct Profile {
        static let plugin = AIToolsPlanSamples.identity("formatter@tools")
        static let catalog = ".claude/plugins/marketplaces/tools"
        static let source = "\(catalog)/plugins/formatter"
        static let install = ".claude/plugins/cache/tools/formatter/1.0.0"

        let fixture: ClaudeProfileFixture

        init() throws {
            fixture = try ClaudeProfileFixture("preview-text")
            try writeManifest(in: Self.install, version: "1.0.0")
            try writeManifest(in: Self.source, version: "1.1.0")
            try fixture.write("old\n", to: "\(Self.install)/skills/format/SKILL.md")
            try fixture.write("new\n", to: "\(Self.source)/skills/format/SKILL.md")
            try fixture.write("## 1.1.0\n- better\n\n## 1.0.0\n- first\n", to: "\(Self.source)/CHANGELOG.md")
            try writeEntry(#""source": "./plugins/formatter""#)
            try fixture.write(
                "{ \"tools\": { \"source\": { \"source\": \"github\", \"repo\": \"example/tools\" }, "
                    + "\"installLocation\": \"\(fixture.home.appending(path: Self.catalog).path)\" } }",
                to: ".claude/plugins/known_marketplaces.json"
            )
            try writeInstall(version: "1.0.0")
        }

        private var planning: AIToolsClaudePlanning { AIToolsClaudePlanning(home: fixture.home, git: { nil }) }

        func plan() async throws -> AIToolsOperationPlan? { try await planning.plan(for: Self.plugin) }

        func preview(asked: Asked = Asked(), isComplete: Bool = true) -> ClaudePluginPreviewText {
            ClaudePluginPreviewText(planning: planning) { installed, new, _ in
                asked.record([installed.path, new.path])
                return ([Asked.file], isComplete)
            }
        }

        func writeManifest(in folder: String, version: String) throws {
            try fixture.write("{ \"version\": \"\(version)\" }", to: "\(folder)/.claude-plugin/plugin.json")
        }

        func writeEntry(_ members: String) throws {
            try fixture.write(
                "{ \"plugins\": [{ \"name\": \"formatter\", \(members) }] }",
                to: "\(Self.catalog)/.claude-plugin/marketplace.json"
            )
        }

        func writeInstall(version: String) throws {
            let path = fixture.home.appending(path: Self.install).path
            try fixture.write(
                "{ \"version\": 2, \"plugins\": { \"formatter@tools\": "
                    + "[{ \"scope\": \"user\", \"version\": \"\(version)\", \"installPath\": \"\(path)\" }] } }",
                to: ".claude/plugins/installed_plugins.json"
            )
        }

        func tearDown() { fixture.tearDown() }
    }
}

private extension ClaudePluginPreviewText {
    @MainActor
    func onMainActor(_ plan: AIToolsOperationPlan) async -> AIToolsPreviewText? {
        await text(for: plan)
    }
}
