import Foundation
import MacUpdaterCore

extension MCPPackageServers {
    /// Reads the real profile of this Mac, so no test may use it. Nothing is read before it is asked.
    static func live(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> MCPPackageServers {
        MCPPackageServers(Dependencies(
            home: home,
            configuration: MCPConfigReader(home: home),
            brewPrefix: { BinaryLocator().locateBrewPrefix() },
            npmPrefix: {
                await MCPPackageLinkNpmPrefix(runner: ProcessRunner(), locate: { await NpmLocator().locate() }).read()
            },
            searchPath: { CleanupPathSnapshotFile().load().flatMap { $0.isApproximate ? nil : $0.entries } },
            processes: LiveProcessInspector()
        ))
    }
}
