import Foundation
import MacUpdaterCore

/// Reads which copy of an agent's command Terminal runs.
struct AgentCommandCheck: Sendable {
    /// With „Narzędzia AI” switched off a run is the same as without this check.
    let isOn: @MainActor @Sendable () -> Bool
    let scan: @Sendable () async -> AgentCLIScan
    let checkedNpmPrefix: @Sendable () async -> String?

    static let live = AgentCommandCheck(
        isOn: { !AIToolsStore.isSwitchedOff(in: .standard) },
        scan: AIToolsAgentCLISource.liveScan,
        checkedNpmPrefix: { await AgentCLIPackageLink.checkedNpmPrefix() }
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
}
