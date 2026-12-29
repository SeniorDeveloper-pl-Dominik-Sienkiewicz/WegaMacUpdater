/// Whether an update of a package reached the command the agent is run by.
public struct AgentCLIUpdateCheck: Equatable, Sendable {
    public enum Outcome: CaseIterable, Equatable, Sendable {
        /// The package and the active command are both updated; the only full success.
        case updated
        /// The package is updated, but the command is run from another copy.
        case anotherCopyActive
        /// The active copy is the package's own and still states an older version.
        case activeStillOld
        case unknown
    }

    private enum Reach { case reached, older, unknown }

    public let agent: AIToolsAgent
    public let outcome: Outcome

    /// `nil` when `updatedKey` is not the package of an agent's command. `newVersion` is the
    /// version the package's own manager states after the update.
    public init?(
        updatedKey: String, newVersion: String?, before: AgentCLIScan, after: AgentCLIScan,
        checkedNpmPrefix: String?
    ) {
        let isPackage = { (install: AgentCLIInstall) in
            AgentCLIPackageLink.link(for: install, checkedNpmPrefix: checkedNpmPrefix) == .linked(key: updatedKey)
        }
        guard let agent = (before.installs + after.installs).first(where: isPackage)?.agent else { return nil }
        self.agent = agent
        outcome = Self.outcome(of: agent, newVersion: newVersion, after: after, isPackage: isPackage)
    }

    private static func outcome(
        of agent: AIToolsAgent, newVersion: String?, after: AgentCLIScan,
        isPackage: (AgentCLIInstall) -> Bool
    ) -> Outcome {
        guard let newVersion, !after.agentsWithUnknownActive.contains(agent),
              let active = after.activeInstall(of: agent)
        else { return .unknown }
        if isPackage(active) {
            return switch reach(of: active, to: newVersion) {
            case .reached: .updated
            case .older: .activeStillOld
            case .unknown: .unknown
            }
        }
        guard let copy = after.installs.first(where: { $0.agent == agent && isPackage($0) }),
              reach(of: copy, to: newVersion) != .older
        else { return .unknown }
        return .anotherCopyActive
    }

    private static func reach(of install: AgentCLIInstall, to newVersion: String) -> Reach {
        guard let version = install.version else { return .unknown }
        if version == newVersion { return .reached }
        // A Homebrew revision (`_1`) is not ordered by the version comparison.
        guard !version.contains("_"), !newVersion.contains("_") else { return .unknown }
        let scheme: VersionScheme = if case .npm = install.owner { .semver } else { .buildNumbered }
        return switch compareVersions(version, newVersion, scheme: scheme) {
        case .orderedAscending: .older
        case .orderedSame, .orderedDescending: .reached
        case .unknown: .unknown
        }
    }
}
