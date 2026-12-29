import Foundation
import MacUpdaterCore
import Synchronization
import Testing
import WegaTestSupport

@testable import WegaMacUpdater

/// An updated package of an agent's command is no full success while Terminal runs another copy.
@Suite("Agent command after a run") @MainActor
struct AgentCommandRunReportTests {
    private static let codex = OutdatedItem(
        key: UpdatePlanner.key(name: "codex", kind: .formula), name: "codex", from: "1.0.0", to: "2.0.0", kind: .formula
    )
    private static let wget = OutdatedItem(
        key: UpdatePlanner.key(name: "wget", kind: .formula), name: "wget", from: "1", to: "2", kind: .formula
    )

    private func report(_ outcome: AgentCLIUpdateCheck.Outcome?) -> UpdateRunReport {
        let planned = [Self.codex, Self.wget]
        let items = planned.map { ItemUpdateOutcome(key: $0.key, name: $0.name, kind: $0.kind, verdict: .succeeded) }
        return UpdateRunReport.make(
            planned: planned, summary: UpdateRunSummary(items: items, diagnostics: [], needsSudoPassword: false),
            agentCommands: outcome.map { [Self.codex.key: $0] } ?? [:],
            finishedAt: Date(timeIntervalSince1970: 1_800_000_000), stillOutdatedKeys: [], confirmed: true
        )
    }

    @Test(arguments: [AgentCLIUpdateCheck.Outcome.anotherCopyActive, .activeStillOld])
    func anotherOrOldActiveCopyNeedsAttention(outcome: AgentCLIUpdateCheck.Outcome) {
        withLanguage(.pl) {
            let report = report(outcome)
            #expect(report.status == .incomplete)
            #expect(report.agentCommandReviewOnly)
            #expect(report.entries(in: .needsAttention).map(\.name) == ["codex"])
            #expect(report.updatedCount == 1)
            #expect(report.entries.first?.note(undo: nil).contains("Terminal") == true)
            // Both packages were updated, so the page must not say that one was not.
            #expect(!report.wegaLine.contains("nie zaktualizowała"))
        }
    }

    @Test func whatTerminalRunsBeingUnknownIsSaidInTheRow() {
        withLanguage(.pl) {
            let report = report(.unknown)
            #expect(report.status == .finished)
            #expect(report.entries.first?.note(undo: nil).contains("Terminal") == true)
            #expect(report.entries.last?.note(undo: nil).contains("Terminal") == false)
        }
        #expect(self.report(.updated).entries.first?.note(undo: nil) == self.report(nil).entries.first?.note(undo: nil))
    }

    // MARK: - when the copies are looked at

    private final class Scans: Sendable {
        let count = Mutex(0)
    }

    private func store(_ defaults: UserDefaults, isOn: Bool, scans: Scans) -> ScanStore {
        let operations = OperationCoordinator()
        var dependencies = ScanStoreDependencies(
            operations: operations, upgrades: UpgradeCoordinator(operations: operations),
            caskAppPathResolver: CaskAppPathResolver(), bundleExists: { _ in true },
            manualScan: { _, _ in ([], 0) }, reportWindowScan: { _, _ in },
            recordUpdateRun: { _ in }, settleAppManagementPermission: { _ in }, undoableUpdates: { [] }
        )
        dependencies.upgradeMutex = UpgradeMutex()
        dependencies.defaults = defaults
        dependencies.agentCommands = AgentCommandCheck(
            isOn: { isOn },
            scan: {
                let isAfter = scans.count.withLock { count in
                    count += 1
                    return count > 1
                }
                let package = AgentCLIInstall(
                    agent: .codex, commandPath: "/fixture/bin/codex", realPath: "/fixture/Cellar/codex",
                    version: isAfter ? "2.0.0" : "1.0.0", owner: .homebrewFormula("codex"), isActive: false
                )
                let other = AgentCLIInstall(
                    agent: .codex, commandPath: "/fixture/home/codex", realPath: "/fixture/home/codex",
                    version: "1.0.0", owner: .vendorInstaller, isActive: true
                )
                return AgentCLIScan(installs: [package, other], agentsWithUnknownActive: [])
            },
            checkedNpmPrefix: { nil }
        )
        return ScanStore(
            resultStore: ScanResultStore(io: ScanStoreRuntimeSnapshotIO()),
            runningApplicationInspector: ScanStoreRuntimeApplicationInspector(),
            dependencies: dependencies, announcer: RecordingAnnouncer()
        )
    }

    @Test func aRunWithAnAgentPackageComparesTheCopiesBeforeAndAfter() async {
        let (defaults, teardown) = TestDefaults.isolated("agent-command-run")
        defer { teardown() }
        let scans = Scans()
        let store = store(defaults, isOn: true, scans: scans)
        let planned = [Self.codex, Self.wget]

        let before = await store.scanAgentCommands(for: planned)
        let outcomes = await store.agentCommandOutcomes(for: planned, since: before)

        #expect(outcomes == [Self.codex.key: .anotherCopyActive])
        #expect(scans.count.withLock { $0 } == 2)
    }

    @Test(arguments: [true, false])
    func otherRunsAndASwitchedOffSectionLookAtNothing(isOn: Bool) async {
        let (defaults, teardown) = TestDefaults.isolated("agent-command-none")
        defer { teardown() }
        let scans = Scans()
        let store = store(defaults, isOn: isOn, scans: scans)
        let planned = isOn ? [Self.wget] : [Self.codex]

        let before = await store.scanAgentCommands(for: planned)
        let outcomes = await store.agentCommandOutcomes(for: planned, since: before)

        #expect(outcomes.isEmpty)
        #expect(scans.count.withLock { $0 } == 0)
    }
}
