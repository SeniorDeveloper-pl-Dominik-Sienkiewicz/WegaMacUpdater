/// What one look at the agent commands found.
public struct AgentCLIScan: Equatable, Sendable {
    public let installs: [AgentCLIInstall]
    /// The agents for which it could not be told which copy `PATH` runs.
    public let agentsWithUnknownActive: Set<AIToolsAgent>

    public init(installs: [AgentCLIInstall], agentsWithUnknownActive: Set<AIToolsAgent>) {
        self.installs = installs
        self.agentsWithUnknownActive = agentsWithUnknownActive
    }

    public func activeInstall(of agent: AIToolsAgent) -> AgentCLIInstall? {
        installs.first { $0.agent == agent && $0.isActive }
    }

    /// The agents whose command is now run from another place or another installer than in
    /// `previous`. An upgrade in place is not a change, and neither is a first appearance.
    public func activeChanges(since previous: AgentCLIScan) -> [AgentCLIActiveChange] {
        let unknown = agentsWithUnknownActive.union(previous.agentsWithUnknownActive)
        return previous.installs
            .filter { $0.isActive && !unknown.contains($0.agent) }
            .compactMap { before in
                let now = activeInstall(of: before.agent)
                guard now?.commandPath != before.commandPath || now?.owner != before.owner else { return nil }
                return AgentCLIActiveChange(previous: before, current: now)
            }
    }
}

public struct AgentCLIActiveChange: Equatable, Sendable {
    public let previous: AgentCLIInstall
    /// `nil` when `PATH` no longer finds the command.
    public let current: AgentCLIInstall?

    public init(previous: AgentCLIInstall, current: AgentCLIInstall?) {
        self.previous = previous
        self.current = current
    }
}
