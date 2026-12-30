import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Update of a program installed by uv tool")
struct UVToolChangeProviderTests {
    private typealias Mac = UVToolMac
    private let target = AIToolsChangeTarget.update(UVToolMac.item)

    private func plan(_ provider: UVToolChangeProvider) async throws -> AIToolsChangePlan {
        guard case .ready(let plan) = try await provider.finding(for: target) else { throw AIToolsChangeBlock.unreadable }
        return plan
    }

    // MARK: - The plan

    @Test func anOlderToolGivesAPlanAndTheReadChangesNothing() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let before = mac.files.fingerprint()
        let runner = UVToolRunner()

        let plan = try await plan(mac.provider(runner))

        #expect(plan.method == .uv)
        #expect(plan.installed == AIToolsChangeState(version: "1.0.0"))
        #expect(plan.candidate == AIToolsChangeState(version: "1.1.0"))
        #expect(plan.consents == [.uncheckedContent])
        #expect(plan.recovery == nil)
        #expect(try await mac.provider().finding(for: target) == .ready(plan), "a second read gives an equal plan")
        #expect(mac.files.fingerprint() == before)
        #expect(runner.requests.map(\.arguments) == [["--version"]])
    }

    @Test(arguments: ["1.0.0", "0.9"])
    func aToolThatIsNotOlderHasNothingToUpdate(newest: String) async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let index = UVToolIndex([newest: [.init(name: "docs_tool.tar.gz")]])
        #expect(try await mac.provider(UVToolRunner(), index).finding(for: target) == .nothingToUpdate)
    }

    @Test(arguments: [
        UVToolIndex.File(name: "docs_tool-1.1.0.tar.gz"), .init(python: ">=3.13"), .init(name: "docs_tool-1.1.0-cp313-cp313-macosx_11_0_arm64.whl"),
    ])
    func aReleaseThatWouldBeBuiltIsNotOffered(file: UVToolIndex.File) async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let index = UVToolIndex(["1.0.5": [.init()], "1.1.0": [file]])
        #expect(try await mac.provider(UVToolRunner(), index).finding(for: target) == .blocked(.notSupported))
    }

    @Test func anotherToolAnotherCommandAndTheReceiptArePartOfThePlan() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let shown = try await plan(mac.provider())
        try mac.files.write("", to: "\(Mac.bin)/newcomer")
        let withCommand = try await plan(mac.provider())
        try mac.addPackage("extra", version: "1", to: "other-tool")
        let withPackage = try await plan(mac.provider())
        try mac.files.write(mac.receipt(rest: "# edited"), to: Mac.receipt)
        let withReceipt = try await plan(mac.provider())
        #expect(shown != withCommand)
        #expect(withCommand != withPackage)
        #expect(withPackage != withReceipt)
    }

    // MARK: - What is refused

    @Test(arguments: [
        #"[{ name = "docs-tool", specifier = "==1.0.0" }]"#, #"[{ name = "docs-tool", specifier = "<2" }]"#,
        #"[{ name = "docs-tool", directory = "/srv/docs" }]"#, #"[{ name = "docs-tool", git = "https://example.com/docs" }]"#,
        #"[{ name = "docs-tool", extras = ["all"] }]"#, #"[{ name = "docs-tool" }, { name = "helper-lib" }]"#,
        #"[{ name = "other-tool" }]"#, "[]",
    ])
    func aToolInstalledInAnotherWayIsLeftAlone(requirements: String) async throws {
        let mac = try Mac()
        defer { mac.remove() }
        try mac.files.write(mac.receipt(requirements: requirements), to: Mac.receipt)
        try await expectBlock(.notSupported, mac)
    }

    @Test(arguments: ["[tool.options]\nexclude-newer = 2026-01-01T00:00:00Z", "[tool.options]", "constraints = []", "[other]"])
    func anySavedOptionOrUnknownKeyIsLeftAlone(rest: String) async throws {
        let mac = try Mac()
        defer { mac.remove() }
        try mac.files.write(mac.receipt(rest: rest), to: Mac.receipt)
        try await expectBlock(.notSupported, mac)
    }

    @Test(arguments: ["home/.config/uv/uv.toml", "system/etc/uv/uv.toml", "system/etc/xdg/uv/uv.toml", "elsewhere/uv/uv.toml", "shared/uv/uv.toml"])
    func ownSettingsOfUVStopTheUpdate(place: String) async throws {
        let mac = try Mac()
        defer { mac.remove() }
        try mac.files.write("", to: place)
        let environment = [
            "XDG_CONFIG_HOME": mac.url("elsewhere").path, "XDG_CONFIG_DIRS": "/nowhere:" + mac.url("shared").path,
        ]
        #expect(try await mac.provider(environment: environment).finding(for: target) == .blocked(.notSupported))
    }

    @Test func aForeignFileInThePlaceOfALauncherIsLeftAlone() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        try mac.files.remove("\(Mac.bin)/docs-server")
        try mac.executable("\(Mac.bin)/docs-server")
        try await expectBlock(.notSupported, mac)
        try mac.files.remove("\(Mac.bin)/docs-server")
        try mac.files.link("\(Mac.bin)/docs-server", to: mac.url("home/.local/share/uv/tools/other-tool/bin/other"))
        try await expectBlock(.notSupported, mac)
    }

    @Test func anotherSourceInThePackageRecordIsLeftAlone() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        try mac.files.write("{}", to: "\(Mac.packages)/docs_tool-1.0.0.dist-info/direct_url.json")
        try await expectBlock(.notSupported, mac)
    }

    @Test(arguments: [
        "\(UVToolMac.tool)/uv-receipt.toml", "\(UVToolMac.tool)/pyvenv.cfg", "\(UVToolMac.tool)/bin/docs-server",
        "\(UVToolMac.bin)/docs-server", "python/bin/python3.12", "\(UVToolMac.packages)/docs_tool-1.0.0.dist-info",
        "\(UVToolMac.packages)/docs_tool-1.0.0.dist-info/RECORD", "\(UVToolMac.packages)/docs_tool/__init__.py",
        "\(UVToolMac.packages)/helper_lib-0.3.dist-info", "\(UVToolMac.packages)/helper_lib/__init__.py",
    ])
    func aToolWithAPartMissingIsUnreadableAndHasNoState(part: String) async throws {
        let mac = try Mac()
        defer { mac.remove() }
        #expect(try await mac.provider().state(of: Mac.item) == AIToolsChangeState(version: "1.0.0"))
        try mac.files.remove(part)
        try await expectBlock(.unreadable, mac)
        #expect(try await mac.provider().state(of: Mac.item) == nil)
    }

    @Test func twoRecordsOfOnePackageAreUnreadable() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        try mac.addPackage("docs-tool", version: "1.1.0", to: "docs-tool")
        try await expectBlock(.unreadable, mac)
    }

    @Test func aRecordThatLeadsOutOfTheToolIsNotTrusted() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        try mac.files.write("../../../../../../../../uv,,\n", to: "\(Mac.packages)/docs_tool-1.0.0.dist-info/RECORD")
        try await expectBlock(.unreadable, mac)
    }

    @Test func aToolThatIsNotThereIsMissing() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let gone = AIToolsChangeTarget.update(.uvTool(name: "gone"))
        #expect(try await mac.provider().finding(for: gone) == .blocked(.itemMissing))
    }

    @Test(arguments: ["../other-tool", "--all", "docs-tool==1.0", "docs-tool@latest", "Docs_Tool", "docs tool", "", "a/b", "-x"])
    func aNameInAnotherFormReachesNeitherACommandNorAnAddress(name: String) async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let runner = UVToolRunner()
        let index = UVToolIndex()
        let provider = mac.provider(runner, index)
        #expect(try await provider.finding(for: .update(.uvTool(name: name))) == .blocked(.notSupported))
        let forged = AIToolsChangePlan(
            target: .update(.uvTool(name: name)), item: .uvTool(name: name), method: .uv, installed: .init(), candidate: nil
        )
        #expect(await provider.perform(forged, operation: UUID()) { _ in } == .couldNotStart)
        #expect(runner.requests.isEmpty)
        #expect(index.requests.isEmpty)
    }

    @Test func onlyACheckedVersionOfUVIsUsed() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        #expect(try await mac.provider(hasUV: false).finding(for: target) == .blocked(.toolMissing))
        for line in ["uv 0.14.1\n", "uv 0.14.7\n", "uv 0.14.00\n", "uv 0.15.0\n", "uv 0.140.0\n", "uv 1.14.0\n", "uv-wrapper 0.14.0\n", "uv 0.14\n", ""] {
            let index = UVToolIndex()
            #expect(try await mac.provider(UVToolRunner(version: line), index).finding(for: target) == .blocked(.toolVersionUnchecked))
            #expect(index.requests.isEmpty)
        }
        #expect(try await plan(mac.provider(UVToolRunner(version: "uv 0.14.0\n"))).candidate?.version == "1.1.0")
    }

    // MARK: - The command

    @Test func theCommandIsExactlyTheOneThatWasTried() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let runner = UVToolRunner()
        let provider = mac.provider(runner, environment: ["UV_DEFAULT_INDEX": "https://example.com", "TOKEN": "x"])

        #expect(await provider.perform(try plan(provider), operation: UUID()) { _ in } == .done)

        let request = try #require(runner.requests.last)
        #expect(request.executableURL == mac.url("uv"))
        #expect(request.arguments == ["tool", "upgrade", "docs-tool"])
        #expect(request.environment == [
            "HOME": mac.url("home").path, "PATH": "/usr/bin:/bin", "UV_NO_CONFIG": "1", "UV_PYTHON_DOWNLOADS": "never",
            "UV_NO_MODIFY_PATH": "1", "UV_TOOL_DIR": mac.url("home/.local/share/uv/tools").path, "UV_TOOL_BIN_DIR": mac.url(Mac.bin).path,
        ])
        #expect(!request.inheritParentEnvironment)
        #expect(request.standardInput == .nullDevice)
        #expect(request.outputLogging == .suppressed)
        #expect(try #require(request.timeout) >= 600)
        #expect(request.idleTimeout == request.timeout)
    }

    @Test func aToolThatChangedSinceThePlanIsNotTouched() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let runner = UVToolRunner()
        let provider = mac.provider(runner)
        let plan = try await plan(provider)
        try mac.files.write(mac.receipt(requirements: #"[{ name = "docs-tool", specifier = "==1.0.0" }]"#), to: Mac.receipt)
        #expect(await provider.perform(plan, operation: UUID()) { _ in } == .couldNotStart)
        #expect(runner.requests.count == 1)
    }

    @Test func eachEndOfTheCommandIsToldApart() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let ends: [(@Sendable () throws -> ProcessResult, AIToolsChangeCommandEnd)] = [
            ({ ProcessResult(exitCode: 2, stdout: "", stderr: "secret") }, .failed),
            ({ throw ProcessRunnerError.cancelled }, .stopped),
            ({ throw CancellationError() }, .stopped),
            ({ throw ProcessRunnerError.timedOut(seconds: 1) }, .tooLong),
            ({ throw CocoaError(.fileNoSuchFile) }, .couldNotStart),
        ]
        for (answer, end) in ends {
            let provider = mac.provider(UVToolRunner(onUpgrade: answer))
            #expect(await provider.perform(try plan(provider), operation: UUID()) { _ in } == end)
        }
    }

    // MARK: - After the command

    private func end(_ mac: Mac, _ answer: ProcessResult = .init(exitCode: 0, stdout: "", stderr: ""), _ change: @escaping @Sendable () throws -> Void) async throws -> AIToolsChangeEnd {
        let provider = mac.provider(UVToolRunner { try change(); return answer })
        let executor = AIToolsChangeExecutor(
            provider: { _ in provider }, copies: NoCopies(), journal: AIToolsOperationJournal(storage: MemoryStorage())
        )
        return await executor.run(try plan(provider), consents: [.uncheckedContent]) { _ in }
    }

    @Test func aCompleteUpgradeIsProvedByWhatIsInstalled() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        #expect(try await end(mac, .init(exitCode: 1, stdout: "", stderr: "")) { try mac.upgrade() } == .ended(.updated, command: .failed))
    }

    @Test func nothingToUpgradeProvesNothing() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let answer = ProcessResult(exitCode: 0, stdout: "", stderr: "Nothing to upgrade\n")
        #expect(try await end(mac, answer) {} == .ended(.unchanged, command: .done))
    }

    @Test func anotherVersionThanTheOneShownIsNotTheUpdate() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        #expect(try await end(mac) { try mac.upgrade(to: "1.2.0") } == .ended(.otherTarget, command: .done))
    }

    @Test func aChangeOfAnythingElseLeavesTheOutcomeOpen() async throws {
        let changes: [@Sendable (Mac) throws -> Void] = [
            { try $0.addPackage("extra", version: "1", to: "other-tool") },
            { try $0.files.write($0.receipt("other-tool", commands: ["other"], rest: "# changed"), to: "home/.local/share/uv/tools/other-tool/uv-receipt.toml") },
            { try $0.files.remove("home/.local/share/uv/tools/other-tool") },
            { try $0.files.write($0.receipt(rest: "[tool.options]\nno-build = true"), to: Mac.receipt) },
        ]
        for change in changes {
            let mac = try Mac()
            defer { mac.remove() }
            #expect(try await end(mac) { try mac.upgrade(); try change(mac) } == .ended(.unconfirmed, command: .done))
        }
    }

    @Test func otherPackagesUnderAnUnchangedToolAreNotNothing() async throws {
        let changes: [@Sendable (Mac) throws -> Void] = [
            { try $0.addPackage("extra", version: "1", to: "docs-tool") },
            { try $0.files.remove("\(Mac.packages)/loose_lib-2.0.dist-info") },
            {
                try $0.files.remove("\(Mac.packages)/helper_lib-0.3.dist-info")
                try $0.addPackage("helper-lib", version: "0.4", to: "docs-tool")
            },
        ]
        for (index, change) in changes.enumerated() {
            let mac = try Mac()
            defer { mac.remove() }
            try mac.addPackage("loose-lib", version: "2.0", to: "docs-tool")
            #expect(try await end(mac) { try change(mac) } == .ended(.unconfirmed, command: .done), "change \(index)")
        }
    }

    @Test func aNeededPackageThatIsGoneAfterTheUpdateLeavesTheOutcomeOpen() async throws {
        struct Case {
            let need: String?
            let isGone: Bool
            let outcome: AIToolsOperationOutcome
        }
        let marked = "Mac_Lib>=1; sys_platform == 'darwin'"
        let cases = [
            Case(need: marked, isGone: true, outcome: .unconfirmed),
            Case(need: marked, isGone: false, outcome: .updated),
            Case(need: nil, isGone: true, outcome: .updated),
            Case(need: "mac-lib; extra == 'all'", isGone: true, outcome: .updated),
        ]
        for each in cases {
            let mac = try Mac()
            defer { mac.remove() }
            try mac.addPackage("mac-lib", version: "1.0", to: "docs-tool")
            let end = try await end(mac) {
                try mac.upgrade(needs: ["helper-lib"] + [each.need].compactMap { $0 })
                if each.isGone { try mac.files.remove("\(Mac.packages)/mac_lib-1.0.dist-info") }
            }
            #expect(end == .ended(each.outcome, command: .done), "\(each)")
        }
    }

    @Test func aNewLauncherInThePlaceOfAForeignFileLeavesTheOutcomeOpen() async throws {
        for name in ["own-script", "docs-new"] {
            let mac = try Mac()
            defer { mac.remove() }
            let end = try await end(mac) {
                try mac.upgrade()
                try? mac.files.remove("\(Mac.bin)/\(name)")
                try mac.executable("\(Mac.tool)/bin/\(name)")
                try mac.files.link("\(Mac.bin)/\(name)", to: mac.url("\(Mac.tool)/bin/\(name)"))
                try mac.files.write(mac.receipt(commands: ["docs-server", name]), to: Mac.receipt)
            }
            #expect(end == .ended(name == "docs-new" ? .updated : .unconfirmed, command: .done))
        }
    }

    @Test func aToolBrokenByAnInterruptionIsNotTakenForTheOldOne() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let end = try await end(mac) {
            try mac.files.remove("\(Mac.packages)/docs_tool/__init__.py")
            throw ProcessRunnerError.cancelled
        }
        #expect(end == .ended(.unconfirmed, command: .stopped))
    }

    @Test func anInterruptionBeforeAnythingWasReplacedLeavesTheOldOne() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        #expect(try await end(mac) { throw ProcessRunnerError.cancelled } == .ended(.unchanged, command: .stopped))
    }

    @Test @MainActor func neitherOutputNorAPathReachesTheLog() async throws {
        let mac = try Mac()
        defer { mac.remove() }
        let marker = "marker-\(UUID().uuidString)"
        let answers: [@Sendable () throws -> ProcessResult] = [
            { ProcessResult(exitCode: 1, stdout: marker, stderr: marker) },
            { throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "/\(marker)"]) },
        ]
        let operation = UUID()
        for answer in answers {
            let provider = mac.provider(UVToolRunner(onUpgrade: answer))
            _ = await provider.perform(try await plan(provider), operation: operation) { _ in }
        }
        let isLogged = { LogStore.shared.entries.contains { $0.operationID == operation } }
        for _ in 0..<10_000 where !isLogged() { await Task.yield() }
        let log = LogStore.shared.entries.map(\.fileText)
        #expect(isLogged(), "the failure itself is logged")
        #expect(!log.contains { $0.contains(marker) || $0.contains(mac.files.home.lastPathComponent) })
    }

    // MARK: - Helpers

    private func expectBlock(_ block: AIToolsChangeBlock, _ mac: Mac) async throws {
        let runner = UVToolRunner()
        let index = UVToolIndex()
        #expect(try await mac.provider(runner, index).finding(for: target) == .blocked(block))
        #expect(runner.requests.isEmpty)
        #expect(index.requests.isEmpty)
    }

    private final class MemoryStorage: UpdateJournalStorage {
        private let data = Mutex<Data?>(nil)

        func read() -> Data? { data.withLock { $0 } }
        func write(_ data: Data) { self.data.withLock { $0 = data } }
    }

    private struct NoCopies: AIToolsRecoveryCopying {
        func makeCopy(of material: AIToolsRecoveryMaterial, for operation: UUID) async throws(AIToolsChangeBlock) {}
        func rememberResult(of material: AIToolsRecoveryMaterial, for operation: UUID, verified: AIToolsChangeState?) async {}
    }
}
