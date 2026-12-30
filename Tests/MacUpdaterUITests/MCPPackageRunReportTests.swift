import Foundation
import MacUpdaterCore
import Synchronization
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// After an update of a package that MCP servers use, its row says what is known about them.
@Suite("MCP servers after a run") @MainActor
struct MCPPackageRunReportTests {
    private nonisolated static let marker = "MARKER-7f3a"
    private static let docs = OutdatedItem(key: "n:docs-server", name: "docs-server", from: "1.0.0", to: "2.0.0", kind: .npm)
    private static let wget = OutdatedItem(key: "f:wget", name: "wget", from: "1", to: "2", kind: .formula)

    // MARK: - the row

    private static func check(
        version: String?, _ process: MCPPackageUpdateCheck.ServerProcess
    ) -> MCPPackageUpdateCheck {
        let servers = [AIToolsAgent.codex, .claudeCode].map { MCPPackageDependents.Server(name: "docs", client: $0) }
        return MCPPackageUpdateCheck(
            MCPPackageDependents(package: .npm("docs-server"), servers: servers),
            versions: [version, version], expected: "2.0.0", process: process
        )
    }

    private static func summary(_ verdict: ItemUpdateVerdict) -> UpdateRunSummary {
        UpdateRunSummary(
            items: [docs, wget].map { ItemUpdateOutcome(key: $0.key, name: $0.name, kind: $0.kind, verdict: verdict) },
            diagnostics: [], needsSudoPassword: false
        )
    }

    private static func report(_ check: MCPPackageUpdateCheck?, verdict: ItemUpdateVerdict = .succeeded) -> UpdateRunReport {
        UpdateRunReport.make(
            planned: [docs, wget], summary: summary(verdict), mcpServers: check.map { [docs.key: $0] } ?? [:],
            finishedAt: Date(timeIntervalSince1970: 1_800_000_000), stillOutdatedKeys: [], confirmed: true
        )
    }

    @Test func theRowSaysTheThreeFactsApartAndHowToConnectAgain() {
        withLanguage(.pl) {
            let report = Self.report(Self.check(version: "2.0.0", .notEstablished))
            let note = report.entries[0].note(undo: nil)

            #expect(note.contains("docs (Claude Code), docs (Codex)"))
            #expect(note.contains("Wersja na dysku: 2.0.0."))
            #expect(note.contains("Działający program: nieustalony"))
            #expect(note.contains("Połączenie: nieustalone."))
            #expect(note.contains("/mcp"))
            #expect(note.contains("w Codex zacznij nową sesję"))
            #expect(report.updatedCount == 2, "the package is counted once and its servers not at all")
            #expect(report.entries[1].note(undo: nil) == Self.report(nil).entries[1].note(undo: nil))
        }
    }

    @Test func anOldProcessOrDiskIsNeverSaidToBeNew() {
        withLanguage(.pl) {
            let running = Self.report(Self.check(version: "2.0.0", .stillOld)).entries[0].note(undo: nil)
            #expect(running.contains("Wersja na dysku: 2.0.0."))
            #expect(running.contains("Działający program: nadal stary."))
            #expect(running.contains("Połączenie: jeszcze nie z nową wersją."))

            let older = Self.report(Self.check(version: "1.0.0", .notEstablished)).entries[0].note(undo: nil)
            #expect(older.contains("nadal starsza, 1.0.0"))
            #expect(!older.contains("/mcp"), "connecting again would start the older version")
            #expect(Self.report(Self.check(version: nil, .notEstablished)).entries[0].note(undo: nil).contains("niepotwierdzona"))
        }
    }

    @Test func aPackageThatWasNotUpdatedSaysNothingAboutItsServers() {
        let failed = Self.report(Self.check(version: "2.0.0", .notEstablished), verdict: .stillOutdated)
        #expect(failed.entries[0].note(undo: nil) == Self.report(nil, verdict: .stillOutdated).entries[0].note(undo: nil))
    }

    // MARK: - when the servers are looked at

    private final class Asked: Sendable {
        let npm = Mutex(0)
    }

    private func store(_ fixture: ClaudeProfileFixture, _ defaults: UserDefaults, isOn: Bool, asked: Asked) -> ScanStore {
        let operations = OperationCoordinator()
        var dependencies = ScanStoreDependencies(
            operations: operations, upgrades: UpgradeCoordinator(operations: operations),
            caskAppPathResolver: CaskAppPathResolver(), bundleExists: { _ in true },
            manualScan: { _, _ in ([], 0) }, reportWindowScan: { _, _ in },
            recordUpdateRun: { _ in }, settleAppManagementPermission: { _ in }, undoableUpdates: { [] }
        )
        dependencies.upgradeMutex = UpgradeMutex()
        dependencies.defaults = defaults
        let home = fixture.home
        dependencies.agentCommands = AgentCommandCheck(
            isOn: { isOn },
            scan: { AgentCLIScan(installs: [], agentsWithUnknownActive: []) },
            checkedNpmPrefix: { nil },
            mcpPackages: MCPPackageServers(.init(
                home: home, configuration: MCPConfigReader(home: home, system: home.appending(path: "system")),
                brewPrefix: { nil },
                npmPrefix: {
                    asked.npm.withLock { $0 += 1 }
                    return home.appending(path: Self.marker)
                },
                searchPath: { nil }, processes: NoProcesses()
            ))
        )
        return ScanStore(
            resultStore: ScanResultStore(io: ScanStoreRuntimeSnapshotIO()),
            runningApplicationInspector: ScanStoreRuntimeApplicationInspector(),
            dependencies: dependencies, announcer: RecordingAnnouncer()
        )
    }

    private func install(version: String, in fixture: ClaudeProfileFixture) throws {
        let folder = "\(Self.marker)/lib/node_modules/docs-server"
        try fixture.write("#!/bin/sh\n", to: "\(folder)/cli")
        try fixture.setPermissions(0o755, at: "\(folder)/cli")
        try fixture.write("{ \"name\": \"docs-server\", \"version\": \"\(version)\", \"bin\": \"cli\" }", to: "\(folder)/package.json")
    }

    private func profile() throws -> ClaudeProfileFixture {
        let fixture = try ClaudeProfileFixture("mcp-run")
        try install(version: "1.0.0", in: fixture)
        let command = "\(Self.marker)/bin/docs-server"
        try fixture.link(command, to: fixture.home.appending(path: "\(Self.marker)/lib/node_modules/docs-server/cli"))
        try fixture.write("""
        { "mcpServers": { "docs": { "command": "\(fixture.home.path)/\(command)", "args": ["\(Self.marker)"] } } }
        """, to: ".claude.json")
        return fixture
    }

    @Test func aRunThatUpdatedAPackageOfAServerReadsItAgainAndLeaksNothing() async throws {
        let fixture = try profile()
        let (defaults, teardown) = TestDefaults.isolated("mcp-run")
        defer { teardown(); fixture.tearDown() }
        let store = store(fixture, defaults, isOn: true, asked: Asked())
        let planned = [Self.docs, Self.wget]

        let before = await store.scanMCPPackages(for: planned)
        try install(version: "2.0.0", in: fixture)
        let checks = await store.mcpServerChecks(for: planned, after: Self.summary(.succeeded), since: before)

        #expect(Array(checks.keys) == [Self.docs.key])
        #expect(checks[Self.docs.key]?.disk == .confirmed("2.0.0"))
        let report = Self.report(checks[Self.docs.key])
        for language in [AppLanguage.pl, .en] {
            let note = withLanguage(language) { report.entries[0].note(undo: nil) }
            #expect(note.contains("docs (Claude Code)"))
            #expect(!note.contains(Self.marker) && !note.contains(fixture.home.path))
        }
        #expect(!String(reflecting: report).contains(Self.marker))
        #expect(await store.mcpServerChecks(for: planned, after: Self.summary(.executionFailed), since: before).isEmpty)
    }

    @Test(arguments: [true, false])
    func otherRunsAndASwitchedOffSectionStartNothing(isOn: Bool) async throws {
        let fixture = try profile()
        let (defaults, teardown) = TestDefaults.isolated("mcp-run-none")
        defer { teardown(); fixture.tearDown() }
        let asked = Asked()
        let store = store(fixture, defaults, isOn: isOn, asked: asked)
        let planned = isOn ? [Self.wget] : [Self.docs]

        let before = await store.scanMCPPackages(for: planned)

        #expect(before.isEmpty)
        #expect(await store.mcpServerChecks(for: planned, after: Self.summary(.succeeded), since: before).isEmpty)
        #expect(asked.npm.withLock { $0 } == 0)
    }
}

private struct NoProcesses: ProcessInspecting {
    func userProcesses() -> [CleanupProcess] { [] }
    func bootTime() -> Date { Date(timeIntervalSince1970: 0) }
}
