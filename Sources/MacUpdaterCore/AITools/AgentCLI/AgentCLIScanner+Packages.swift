extension AgentCLIScanner {
    /// Whether a row of „Aktualizacje” is the package of an agent's command. Nothing is read.
    public static func isAgentPackage(key: String) -> Bool {
        commands.contains { command in
            key == UpdatePlanner.key(name: command.npmPackage, kind: .npm)
                || command.formulas.contains { key == UpdatePlanner.key(name: $0, kind: .formula) }
                || command.casks.contains { key == UpdatePlanner.key(name: $0, kind: .cask) }
        }
    }
}
