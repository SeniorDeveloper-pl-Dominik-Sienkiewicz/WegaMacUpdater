import Foundation
import MacUpdaterCore

/// The updates of skills, uv tools and models of the running app, and their undo. Only
/// `MacUpdaterApp.swift` makes it, once, so no test can reach the real profile.
struct AIToolsLiveChanges {
    private let copies: AIToolsRecoveryCopies
    private let restore: AIToolsRestoreProvider
    private let uvTools: UVToolChangeProvider
    private let providers: AIToolsChangeProviders

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let environment = ProcessInfo.processInfo.environment
        copies = AIToolsRecoveryCopies(history: AIToolsUpdateStore.journal)
        restore = AIToolsRestoreProvider(copies: copies, history: AIToolsUpdateStore.journal, home: home)
        uvTools = UVToolChangeProvider(.init(runner: ProcessRunner(), home: home, environment: environment))
        let ollama: @Sendable () async -> URL? = { await OllamaSettings.live().address }
        providers = AIToolsChangeProviders(
            skillsCLI: SkillCLIChangeProvider(.init(
                runner: ProcessRunner(), home: home, environment: environment,
                searchPath: { await AIToolsAgentCLISource.loginShellSearchPath(home: home) }
            )),
            gitCopies: SkillGitChangeProvider(home: home, git: AIToolsSkillsSource.commandLineGit()),
            uvTools: uvTools,
            models: OllamaChangeProvider(lister: OllamaModelLister(address: ollama), pull: OllamaPull(address: ollama)),
            restore: restore
        )
    }

    /// Whether the newest update of each skill can be taken back.
    @Sendable
    func undos(of items: [AIToolsItem]) async -> [AIToolsItem: AIToolsSkillUndo] {
        var undos: [AIToolsItem: AIToolsSkillUndo] = [:]
        // A skill that a broken update removed is in no folder any more, only in the history.
        for item in Set(items).union(await restore.undoableSkills()) {
            guard let newest = await restore.undoOffers(for: item).last else { continue }
            undos[item] = newest.block.map(AIToolsSkillUndo.blocked) ?? .offered(operation: newest.operation)
        }
        return undos
    }

    @MainActor
    func store(
        after earlierWork: @escaping @Sendable () async -> Void, readAgain: @escaping @MainActor (AIToolsSource) -> Void
    ) -> AIToolsChangeStore {
        .live(
            provider: { [providers] in providers.provider(for: $0) },
            executor: AIToolsChangeExecutor(
                provider: { [providers] in providers.provider(for: $0) }, copies: copies, journal: AIToolsUpdateStore.journal
            ),
            rules: { UpdatePolicyStore.shared.entries }, after: earlierWork, readAgain: readAgain,
            afterChange: { [uvTools] in await Self.reconnectText(after: $0, uvTools: uvTools) }
        )
    }

    /// Settles, by reading alone, what an earlier launch left unfinished, then drops the old copies.
    func settleInterrupted() async {
        do {
            try await AIToolsInterruptedChanges(
                journal: AIToolsUpdateStore.journal, provider: { [providers] in providers.provider(reading: $0) },
                restore: restore
            ).settle()
        } catch {
            // The text of an error can hold a path.
            WegaLog.warning(.app, "Interrupted AI tools changes could not be settled: \(type(of: error))")
        }
        await removeOldCopies()
    }

    /// Copies that an open change needs are kept by the journal's own word.
    func removeOldCopies() async { await copies.cleanUp(keeping: []) }

    /// What to do so that the MCP servers of this uv tool start the new version, when there are any.
    private static func reconnectText(
        after item: AIToolsItem, uvTools: UVToolChangeProvider
    ) async -> (@Sendable () -> String)? {
        guard case .uvTool(let name) = item, let installed = try? await uvTools.state(of: item),
              let check = await MCPPackageServers.live().check(after: .uvTool(name), expectedVersion: installed.version)
        else { return nil }
        let text: @Sendable () -> String = { AIToolsMCPUpdateText.sentence(check) }
        return text
    }
}
