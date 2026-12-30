import Foundation
@testable import MacUpdaterCore
import Testing

@Suite("Agent CLI after an update of its package")
struct AgentCLIUpdateCheckTests {
    private let key = UpdatePlanner.key(name: "codex", kind: .formula)

    private func formula(_ version: String?, active: Bool = true) -> AgentCLIInstall {
        AgentCLIInstall(
            agent: .codex, commandPath: "/fixture/brew/bin/codex", realPath: "/fixture/brew/Cellar/codex",
            version: version, owner: .homebrewFormula("codex"), isActive: active
        )
    }

    private func vendor(_ version: String) -> AgentCLIInstall {
        AgentCLIInstall(
            agent: .codex, commandPath: "/fixture/home/bin/codex", realPath: "/fixture/home/codex",
            version: version, owner: .vendorInstaller, isActive: true
        )
    }

    private func check(
        _ after: [AgentCLIInstall], newVersion: String? = "0.180.0", unknownActive: Set<AIToolsAgent> = []
    ) -> AgentCLIUpdateCheck? {
        AgentCLIUpdateCheck(
            updatedKey: key, newVersion: newVersion,
            before: AgentCLIScan(installs: [formula("0.150.0")], agentsWithUnknownActive: []),
            after: AgentCLIScan(installs: after, agentsWithUnknownActive: unknownActive),
            checkedNpmPrefix: nil
        )
    }

    @Test
    func onlyThePackagesOfAgentCommandsAreLookedAt() {
        let agents = [("codex", OutdatedItem.Kind.formula), ("claude-code", .cask), ("@google/gemini-cli", .npm)]
        #expect(agents.allSatisfy { AgentCLIScanner.isAgentPackage(key: UpdatePlanner.key(name: $0.0, kind: $0.1)) })
        // The app and the command share a name, not a package.
        let others = [("claude", OutdatedItem.Kind.cask), ("claude-code", .formula), ("codex", .npm), ("wget", .formula)]
        #expect(!others.contains { AgentCLIScanner.isAgentPackage(key: UpdatePlanner.key(name: $0.0, kind: $0.1)) })
    }

    @Test
    func theActiveCopyAtTheNewVersionIsTheOnlyFullSuccess() {
        #expect(check([formula("0.180.0")]) == check([formula("0.181.0")]))
        #expect(check([formula("0.180.0")])?.outcome == .updated)
        #expect(check([formula("0.180.0")])?.agent == .codex)
    }

    @Test
    func anOldActiveCopyIsNotSuccess() {
        #expect(check([formula("0.150.0")])?.outcome == .activeStillOld)
    }

    @Test
    func anotherActiveCopyIsNotSuccessEvenAtTheSameVersion() {
        #expect(check([vendor("0.180.0"), formula("0.180.0", active: false)])?.outcome == .anotherCopyActive)
    }

    @Test
    func whatCannotBeReadIsNotSuccess() {
        #expect(check([formula(nil)])?.outcome == .unknown)
        #expect(check([formula("0.180.0")], newVersion: nil)?.outcome == .unknown)
        #expect(check([formula("0.180.0")], unknownActive: [.codex])?.outcome == .unknown)
        #expect(check([])?.outcome == .unknown)
        #expect(check([formula("0.180.0", active: false)])?.outcome == .unknown)
        // The package itself did not arrive at the new version.
        #expect(check([vendor("0.180.0"), formula("0.150.0", active: false)])?.outcome == .unknown)
        // A formula revision cannot be ordered against the version without it.
        #expect(check([formula("0.180.0")], newVersion: "0.180.0_1")?.outcome == .unknown)
    }

    @Test
    func aPackageThatIsNoAgentCommandHasNothingToCheck() {
        let check = AgentCLIUpdateCheck(
            updatedKey: UpdatePlanner.key(name: "wget", kind: .formula), newVersion: "1.0",
            before: AgentCLIScan(installs: [formula("0.150.0")], agentsWithUnknownActive: []),
            after: AgentCLIScan(installs: [formula("0.180.0")], agentsWithUnknownActive: []),
            checkedNpmPrefix: nil
        )

        #expect(check == nil)
    }
}
