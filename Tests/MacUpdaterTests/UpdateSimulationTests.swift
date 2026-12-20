import Testing
@testable import MacUpdaterCore

@Suite("Simulate update groups without changing the queue")
struct UpdateSimulationTests {
    private func app(_ name: String) -> OutdatedItem {
        OutdatedItem(key: "c:" + name, name: name, from: "1", to: "2", kind: .cask)
    }

    @Test func riskAndRecoveryOrderGroupsWithoutMovingTiesOrRunningCommands() {
        let targets = ["danger", "limited", "missing", "unknown", "safe", "alsoSafe"].map(app)
        let preview = UpdateSimulation(targets: targets,
                                       protection: ["danger": .protected, "limited": .unprotected(.noAppBundle),
                                                    "safe": .protected, "alsoSafe": .protected, "unknown": .protected],
                                       downloads: ["danger": .init(token: "danger", url: nil, sha256: nil)],
                                       risks: ["c:safe": .lower, "c:alsoSafe": .lower])
        #expect(preview.groups.map(\.tier) == [.lower, .protectedUnknown, .unknown, .limited, .high])
        #expect(preview.groups.flatMap(\.items).map(\.name) == ["safe", "alsoSafe", "unknown", "missing", "limited", "danger"])
        #expect(preview.groups.first?.commands == [UpdatePlanner.caskUpgradeCommand(tokens: ["alsoSafe", "safe"])])
        #expect(targets.first?.name == "danger")
    }

    @Test func unknownEvidenceAndNonCasksNeverInheritProtectionFromANamesake() {
        let tool = OutdatedItem(key: "f:tool", name: "tool", from: nil, to: nil, kind: .formula)
        let preview = UpdateSimulation(targets: [tool, app("tool")], protection: ["tool": .protected],
                                       downloads: [:], risks: ["c:tool": .high])
        #expect(preview.groups.map(\.tier) == [.unknown, .high])
        #expect(preview.groups.first?.commands.map(\.arguments) == [["upgrade", "--", "tool"]])
        #expect(UpdateSimulation(targets: [], protection: [:], downloads: [:], risks: [:]).groups.isEmpty)
    }

    @Test func versionEvidenceSeparatesAdoptionFromThePackageManagerListing() {
        let adopted = OutdatedItem(key: "m:demo", name: "demo", from: "1", to: "2", kind: .cask)
        #expect(UpdateSimulation.origin(of: adopted) == .bundleAndCask)
        #expect(UpdateSimulation.origin(of: app("demo")) == .homebrew)
    }
}
