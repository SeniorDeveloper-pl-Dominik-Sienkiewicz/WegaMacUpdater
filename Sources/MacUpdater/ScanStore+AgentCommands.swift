import Foundation
import MacUpdaterCore

/// Reads which copy of an agent's command Terminal runs, and which MCP servers use a package.
struct AgentCommandCheck: Sendable {
    /// With „Narzędzia AI” switched off a run is the same as without this check.
    let isOn: @MainActor @Sendable () -> Bool
    let scan: @Sendable () async -> AgentCLIScan
    let checkedNpmPrefix: @Sendable () async -> String?
    var mcpPackages: MCPPackageServers?

    static let live = AgentCommandCheck(
        isOn: { !AIToolsStore.isSwitchedOff(in: .standard) },
        scan: AIToolsAgentCLISource.liveScan,
        checkedNpmPrefix: { await AgentCLIPackageLink.checkedNpmPrefix() },
        mcpPackages: .live()
    )
}

extension ScanStore {
    /// The copies before the run; `nil` when no planned row is the package of an agent's command,
    /// so that every other run starts nothing more.
    func scanAgentCommands(for planned: [OutdatedItem]) async -> AgentCLIScan? {
        guard let check = dependencies.agentCommands, check.isOn(),
              planned.contains(where: { AgentCLIScanner.isAgentPackage(key: $0.key) })
        else { return nil }
        return await check.scan()
    }

    /// By the key of the row. A row that is not the package of an agent's command has no outcome.
    func agentCommandOutcomes(
        for planned: [OutdatedItem], since before: AgentCLIScan?
    ) async -> [String: AgentCLIUpdateCheck.Outcome] {
        guard let before, let check = dependencies.agentCommands else { return [:] }
        async let after = check.scan()
        async let prefix = check.checkedNpmPrefix()
        let (copies, npmPrefix) = await (after, prefix)
        return planned.reduce(into: [:]) { outcomes, item in
            outcomes[item.key] = AgentCLIUpdateCheck(
                updatedKey: item.key, newVersion: item.to, before: before, after: copies, checkedNpmPrefix: npmPrefix
            )?.outcome
        }
    }

    // MARK: - MCP servers

    /// The planned packages that MCP servers use. With none of them, nothing is looked at after the run.
    func scanMCPPackages(for planned: [OutdatedItem]) async -> [MCPPackageDependents] {
        guard let check = dependencies.agentCommands, check.isOn(), let packages = check.mcpPackages else { return [] }
        let keys = Set(planned.filter { $0.kind != .appStore }.map(\.key))
        return keys.isEmpty ? [] : await packages.dependents(ofPackagesUnder: keys)
    }

    /// By the key of the row, only for the packages that were updated.
    func mcpServerChecks(
        for planned: [OutdatedItem], after summary: UpdateRunSummary, since before: [MCPPackageDependents]
    ) async -> [String: MCPPackageUpdateCheck] {
        let updated = Set(summary.items.filter { $0.verdict == .succeeded }.map(\.key))
        let updates = before.compactMap { dependents -> MCPPackageServers.Update? in
            guard let key = dependents.package.updateKey, updated.contains(key),
                  let item = planned.first(where: { $0.key == key }) else { return nil }
            return .init(package: dependents.package, expectedVersion: item.to, before: dependents.servers)
        }
        guard !updates.isEmpty, let packages = dependencies.agentCommands?.mcpPackages else { return [:] }
        return await packages.checks(after: updates).reduce(into: [:]) { checks, check in
            if let key = check.package.updateKey { checks[key] = check }
        }
    }
}
