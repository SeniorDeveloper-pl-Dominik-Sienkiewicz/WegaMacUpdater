import Foundation
import MacUpdaterCore

extension AIToolsAgentCLISource {
    /// The source of the running app. Each read asks the login shell for its `PATH`, the same way
    /// „Porządki” does, and nothing of the answer is kept.
    static func live(vendorPage: @escaping @Sendable (AIToolsAgent) -> URL? = { _ in nil }) -> Self {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let shellPath = ProcessInfo.processInfo.environment["SHELL"] ?? SystemPaths.defaultLoginShell
        return AIToolsAgentCLISource(
            scan: {
                let path = await CleanupPathReader(
                    runner: ProcessRunner(), shellPath: shellPath, home: home, user: NSUserName(), now: Date.init
                ).read()
                let searchPath: [String]? = if case let .captured(snapshot) = path { snapshot.entries } else { nil }
                return AgentCLIScanner(
                    home: home,
                    brewPrefix: BinaryLocator().locateBrewPrefix(),
                    projectFolders: CleanupProjectRoots.roots(from: .standard, home: home)
                ).scan(searchPath: searchPath)
            },
            checkedNpmPrefix: { await AgentCLIPackageLink.checkedNpmPrefix() },
            vendorPage: vendorPage
        )
    }
}
