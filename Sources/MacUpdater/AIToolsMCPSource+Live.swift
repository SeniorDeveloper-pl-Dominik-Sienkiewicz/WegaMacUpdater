import Foundation
import MacUpdaterCore

extension AIToolsMCPSource {
    /// Reads the real profile of this Mac, so no test may use it. `PATH` is the one the user let Wega
    /// read for „Porządki”; until then a program given by name alone stays without a package.
    static func live(home: URL) -> AIToolsMCPSource {
        AIToolsMCPSource(home: home, configuration: MCPConfigReader(home: home)) {
            let locator = NpmLocator()
            let npmPrefix = await MCPPackageLinkNpmPrefix(runner: ProcessRunner(), locate: { await locator.locate() }).read()
            let path = CleanupPathSnapshotFile().load().flatMap { $0.isApproximate ? nil : $0.entries }
            return MCPPackageLinker(
                home: home, brewPrefix: BinaryLocator().locateBrewPrefix(), npmPrefix: npmPrefix, searchPath: path
            )
        }
    }
}
