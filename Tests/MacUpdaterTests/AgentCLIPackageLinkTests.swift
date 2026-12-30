import Foundation
@testable import MacUpdaterCore
import Testing

@Suite("Package link of an agent CLI")
struct AgentCLIPackageLinkTests {
    private func codex(_ owner: AgentCLIOwner, realPath: String = "/fixture/bin/codex") -> AgentCLIInstall {
        AgentCLIInstall(
            agent: .codex, commandPath: "/fixture/bin/codex", realPath: realPath,
            version: "0.150.0", owner: owner, isActive: true
        )
    }

    private var npmCodex: AgentCLIInstall {
        codex(.npm(prefix: "/fixture/npm"), realPath: "/fixture/npm/lib/node_modules/@openai/codex/bin/codex.js")
    }

    private var rows: [OutdatedItem] {
        UpdatePlanner.outdatedItems(
            brew: nil, mas: [],
            npm: [NpmGlobalOutdated(name: "@openai/codex", installedVersion: "0.150.0", latestVersion: "0.180.0")]
        )
    }

    @Test
    func theSameCodexHasTheKeyOfTheRowUpdatesAlreadyShows() throws {
        let link = AgentCLIPackageLink.link(for: npmCodex, checkedNpmPrefix: "/fixture/npm")

        #expect(link == .linked(key: try #require(rows.first).key))
    }

    @Test(arguments: [
        (AgentCLIOwner.homebrewFormula("codex"), OutdatedItem.Kind.formula),
        (.homebrewCask("codex"), .cask),
    ])
    func homebrewCopyHasTheKeyOfItsFormulaOrCask(owner: AgentCLIOwner, kind: OutdatedItem.Kind) {
        let link = AgentCLIPackageLink.link(for: codex(owner), checkedNpmPrefix: nil)

        #expect(link == .linked(key: UpdatePlanner.key(name: "codex", kind: kind)))
    }

    @Test
    func aRuleSetOnTheLinkedKeyHidesTheRowOfUpdates() {
        guard case let .linked(key) = AgentCLIPackageLink.link(for: npmCodex, checkedNpmPrefix: "/fixture/npm")
        else { Issue.record("not linked"); return }

        #expect(UpdatePlanner.applyPolicies(rows, policies: [key: .pinned(version: "0.150.0")]).isEmpty)
    }

    @Test(arguments: [
        ("/fixture/other" as String?, AgentCLINoLink.otherNpmPrefix),
        (nil, .npmPrefixUnknown),
    ])
    func onlyThePrefixWegaChecksIsLinked(checked: String?, reason: AgentCLINoLink) {
        #expect(AgentCLIPackageLink.link(for: npmCodex, checkedNpmPrefix: checked) == .notLinked(reason))
    }

    @Test(arguments: [
        (AgentCLIOwner.vendorInstaller, AgentCLINoLink.vendorInstaller),
        (.application("Claude"), .application("Claude")),
        (.notEstablished(.versionManager), .unknownOwner(.versionManager)),
    ])
    func copyNoPackageManagerOwnsHasNoLink(owner: AgentCLIOwner, reason: AgentCLINoLink) {
        #expect(AgentCLIPackageLink.link(for: codex(owner), checkedNpmPrefix: "/fixture/npm") == .notLinked(reason))
    }

    @Test(arguments: [
        (Int32(0), "/fixture/npm\n", "/fixture/npm"),
        (1, "/fixture/npm\n", nil),
        (0, "npm warn something\n/fixture/npm\n", nil),
        (0, "", nil),
    ])
    func thePrefixIsWhatNpmItselfAnswers(exitCode: Int32, output: String, prefix: String?) async {
        let read = await AgentCLIPackageLink.checkedNpmPrefix(
            locate: { URL(filePath: "/fixture/bin/npm") },
            runner: StubProcessRunner(result: ProcessResult(exitCode: exitCode, stdout: output, stderr: "")),
            resolve: { $0 }
        )

        #expect(read == prefix)
    }
}
