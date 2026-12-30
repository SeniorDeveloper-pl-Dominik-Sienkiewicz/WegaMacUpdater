import Foundation
import MacUpdaterCore

extension AIToolsAgentCLISource {
    /// The source of the running app. Each read asks the login shell for its `PATH`, the same way
    /// „Porządki” does, and nothing of the answer is kept.
    static func live(vendorPage: @escaping @Sendable (AIToolsAgent) -> URL? = { _ in nil }) -> Self {
        AIToolsAgentCLISource(
            scan: liveScan, checkedNpmPrefix: { await AgentCLIPackageLink.checkedNpmPrefix() }, vendorPage: vendorPage
        )
    }

    @Sendable
    static func liveScan() async -> AgentCLIScan {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let searchPath = await loginShellSearchPath(home: home)
        return AgentCLIScanner(
            home: home,
            brewPrefix: BinaryLocator().locateBrewPrefix(),
            projectFolders: CleanupProjectRoots.roots(from: .standard, home: home)
        ).scan(searchPath: searchPath)
    }

    /// `nil` when the login shell did not answer.
    static func loginShellSearchPath(home: URL) async -> [String]? {
        let shellPath = ProcessInfo.processInfo.environment["SHELL"] ?? SystemPaths.defaultLoginShell
        let path = await CleanupPathReader(
            runner: ProcessRunner(), shellPath: shellPath, home: home, user: NSUserName(), now: Date.init
        ).read()
        return if case let .captured(snapshot) = path { snapshot.entries } else { nil }
    }
}
