import Foundation
import Synchronization
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("MCP servers that share an updated package")
struct MCPPackageServersTests {
    private static let marker = "MARKER-7f3a"
    private typealias Server = MCPPackageDependents.Server

    // MARK: - grouping

    @Test func aPackageIsOneGroupWithEveryServerAndClientThatUsesIt() {
        let docs = AIToolsMCPPackage.npm("docs-server")
        let groups = MCPPackageDependents.groups(of: [
            (Self.server("web", .geminiCLI), .package(.uvTool("web-tool"))),
            (Self.server("docs", .codex), .package(docs)),
            (Self.server("notes", .claudeCode), .package(docs)),
            (Self.server("docs", .claudeCode), .package(docs)),
            (Self.server("docs", .claudeCode, scope: .managed), .package(docs)),
            (Self.server("docs", .geminiCLI), .package(.homebrewFormula("docs-server", tap: nil))),
            (Self.server("lost", .codex), AIToolsMCPPackageLink.none(.programMissing)),
            (Self.server("remote", .codex), nil),
        ])

        #expect(groups.map(\.package) == [.homebrewFormula("docs-server", tap: nil), docs, .uvTool("web-tool")])
        #expect(groups[1].servers == [
            Server(name: "docs", client: .claudeCode), Server(name: "docs", client: .codex),
            Server(name: "notes", client: .claudeCode),
        ])
        #expect(groups[1].clients == [.claudeCode, .codex])
    }

    // MARK: - the three facts

    struct DiskCase: Sendable {
        let versions: [String?]
        let expected: String?
        let disk: MCPPackageUpdateCheck.Disk

        init(_ versions: [String?], expected: String?, _ disk: MCPPackageUpdateCheck.Disk) {
            self.versions = versions
            self.expected = expected
            self.disk = disk
        }
    }

    @Test(arguments: [
        DiskCase(["2.0.0", "2.0.0"], expected: "2.0.0", .confirmed("2.0.0")),
        DiskCase(["2.1.0"], expected: "2.0.0", .confirmed("2.1.0")),
        DiskCase(["2.0.0"], expected: nil, .confirmed("2.0.0")),
        DiskCase(["2.0.0", "1.9.0"], expected: "2.0.0", .older("1.9.0")),
        DiskCase(["2.0.0", nil], expected: "2.0.0", .notConfirmed),
        DiskCase(["2.0.0", "1.9.0"], expected: nil, .notConfirmed),
        DiskCase(["2.0.0"], expected: "2.0.0_1", .notConfirmed),
        DiskCase(["/srv/\(marker)"], expected: nil, .notConfirmed),
        DiskCase([], expected: "2.0.0", .notConfirmed),
    ])
    func theVersionOnDiskIsConfirmedOnlyWhenEveryServerHasIt(sample: DiskCase) {
        #expect(Self.check(sample.versions, expected: sample.expected, .notEstablished).disk == sample.disk)
    }

    @Test func anOldProcessLeavesOnlyTheVersionOnDiskConfirmed() {
        let old = Self.check(["2.0.0"], expected: "2.0.0", .stillOld)
        #expect(old.disk == .confirmed("2.0.0"))
        #expect(old.connection == .notReady)

        let unknown = Self.check(["2.0.0"], expected: "2.0.0", .notEstablished)
        #expect(unknown.disk == .confirmed("2.0.0"))
        #expect(unknown.connection == .notEstablished)
    }

    // MARK: - read from this Mac

    @Test func anUpdatedNpmPackageIsReadAgainForBothItsClients() async throws {
        let mac = try ServerMac()
        defer { mac.files.tearDown() }
        try mac.installNpm("docs-server", version: "1.0.0")
        try mac.configure(claude: "docs-server", codex: "docs-server")
        let servers = mac.servers()

        let before = await servers.dependents(ofPackagesUnder: ["n:docs-server", "f:other"])
        try mac.installNpm("docs-server", version: "2.0.0")
        let checks = await servers.checks(after: before.map {
            .init(package: $0.package, expectedVersion: "2.0.0", before: $0.servers)
        })

        #expect(before.map(\.clients) == [[.claudeCode, .codex]])
        #expect(checks.map(\.package) == [.npm("docs-server")])
        #expect(checks.first?.servers == before.first?.servers)
        #expect(checks.first?.disk == .confirmed("2.0.0"))
        #expect(checks.first?.process == .notEstablished)
    }

    @Test func anotherPackageOfAServerStartsNoNpmAndReadsNoProcess() async throws {
        let mac = try ServerMac()
        defer { mac.files.tearDown() }
        try mac.installNpm("docs-server", version: "1.0.0")
        try mac.configure(claude: "docs-server", codex: "docs-server")

        #expect(await mac.servers().dependents(ofPackagesUnder: ["n:other", "f:docs-server"]).isEmpty)
        #expect(await mac.servers().checks(after: []).isEmpty)
        #expect(await mac.servers().check(after: .uvTool("other"), expectedVersion: nil) == nil)
        #expect(mac.asked.withLock { $0 } == [])
        #expect(await mac.servers().dependents(ofPackagesUnder: ["n:docs-server"]).count == 1)
        #expect(mac.asked.withLock { $0 } == ["npm"])
    }

    @Test(arguments: [("1.0.0", MCPPackageUpdateCheck.ServerProcess.stillOld), ("2.0.0", .notEstablished)])
    func onlyAProgramRunFromAnotherVersionsFolderIsAnOldProcess(
        running: String, expected: MCPPackageUpdateCheck.ServerProcess
    ) async throws {
        let mac = try ServerMac()
        defer { mac.files.tearDown() }
        try mac.installFormula("docs-server", version: "2.0.0")
        try mac.configure(claude: "docs-server", codex: nil, in: "brew/bin")
        let folder = mac.path("brew/Cellar/docs-server/\(running)")
        let servers = mac.servers(running: [
            "\(folder)/bin/docs-server",
            // The same names elsewhere prove nothing about the server.
            mac.path("brew/Cellar/docs-server/1.0.0/bin/other"), "/srv/docs-server",
        ])

        let check = await servers.check(after: .homebrewFormula("docs-server", tap: nil), expectedVersion: "2.0.0")

        #expect(check?.disk == .confirmed("2.0.0"))
        #expect(check?.process == expected)
    }

    @Test func aServerWhoseProgramIsGoneAfterTheUpdateIsNotConfirmed() async throws {
        let mac = try ServerMac()
        defer { mac.files.tearDown() }
        try mac.configure(claude: "docs-server", codex: nil)
        let server = Server(name: "docs", client: .claudeCode)

        let checks = await mac.servers().checks(after: [
            .init(package: .npm("docs-server"), expectedVersion: "2.0.0", before: [server]),
        ])

        #expect(checks.map(\.servers) == [[server]])
        #expect(checks.first?.disk == .notConfirmed)
    }

    @Test func aUvToolIsReadFromItsOwnRecord() async throws {
        let mac = try ServerMac()
        defer { mac.files.tearDown() }
        try mac.installUvTool("docs-tool", command: "docs-server", version: "2.0.0")
        try mac.configure(claude: "docs-server", codex: "docs-server", in: "home/.local/bin")

        let check = await mac.servers().check(after: .uvTool("docs-tool"), expectedVersion: nil)

        #expect(check?.disk == .confirmed("2.0.0"))
        #expect(check?.clients == [.claudeCode, .codex])
    }

    @Test func noArgumentPlaceOrEnvironmentIsInACheckAndNoFileChanges() async throws {
        let mac = try ServerMac(place: Self.marker)
        defer { mac.files.tearDown() }
        try mac.installNpm("docs-server", version: "2.0.0")
        try mac.configure(claude: "docs-server", codex: "docs-server", secret: Self.marker)
        let before = mac.files.fingerprint()

        let dependents = await mac.servers().dependents(ofPackagesUnder: ["n:docs-server"])
        let check = try #require(await mac.servers().check(after: .npm("docs-server"), expectedVersion: "2.0.0"))

        #expect(check.servers.count == 2)
        for value in [dependents, check] as [Any] {
            var dumped = ""
            dump(value, to: &dumped)
            #expect(!(dumped + String(reflecting: value)).contains(Self.marker))
            #expect(!dumped.contains(mac.files.home.path))
        }
        #expect(mac.files.fingerprint() == before)
    }

    // MARK: - helpers

    private static func server(_ name: String, _ client: AIToolsAgent, scope: AIToolsScope = .user) -> AIToolsMCPServer {
        AIToolsMCPServer(name: name, client: client, scope: scope, plugin: nil, launch: nil)
    }

    private static func check(
        _ versions: [String?], expected: String?, _ process: MCPPackageUpdateCheck.ServerProcess
    ) -> MCPPackageUpdateCheck {
        MCPPackageUpdateCheck(
            MCPPackageDependents(package: .npm("docs-server"), servers: [Server(name: "docs", client: .codex)]),
            versions: versions, expected: expected, process: process
        )
    }
}

/// A temporary Mac with npm, Homebrew and uv folders and the settings of two clients.
private final class ServerMac: Sendable {
    let files: ClaudeProfileFixture
    /// What was started or listed, in order.
    let asked = Mutex<[String]>([])
    private let npm: String

    init(place: String = "npm") throws {
        files = try ClaudeProfileFixture("mcp-servers")
        npm = place
    }

    func path(_ path: String) -> String { files.home.appending(path: path).path }

    func servers(running: [String] = []) -> MCPPackageServers {
        let home = files.home
        let prefix = home.appending(path: npm)
        return MCPPackageServers(.init(
            home: home.appending(path: "home"),
            configuration: MCPConfigReader(home: home.appending(path: "home"), system: home.appending(path: "system")),
            brewPrefix: { home.appending(path: "brew") },
            npmPrefix: {
                self.asked.withLock { $0.append("npm") }
                return prefix
            },
            searchPath: { nil },
            processes: FakeProcesses(mac: self, paths: running)
        ))
    }

    func configure(claude: String, codex: String?, in folder: String? = nil, secret: String = "x") throws {
        let folder = path(folder ?? "\(npm)/bin")
        try files.write("""
        { "mcpServers": { "docs": {
          "command": "\(folder)/\(claude)", "args": ["--key", "\(secret)"], "env": { "TOKEN": "\(secret)" }
        } } }
        """, to: "home/.claude.json")
        guard let codex else { return }
        try files.write("""
        [mcp_servers.docs]
        command = "\(folder)/\(codex)"
        args = ["\(secret)"]
        env = { TOKEN = "\(secret)" }
        """, to: "home/.codex/config.toml")
    }

    func installNpm(_ name: String, version: String) throws {
        let folder = "\(npm)/lib/node_modules/\(name)"
        try executable("\(folder)/cli")
        try files.write("{ \"name\": \"\(name)\", \"version\": \"\(version)\", \"bin\": \"cli\" }", to: "\(folder)/package.json")
        try link("\(npm)/bin/\(name)", to: "\(folder)/cli")
    }

    func installFormula(_ name: String, version: String) throws {
        let keg = "brew/Cellar/\(name)/\(version)"
        try executable("\(keg)/bin/\(name)")
        try files.write("", to: "\(keg)/.brew/\(name).rb")
        try files.write(#"{ "source": { "tap": "homebrew/core" } }"#, to: "\(keg)/INSTALL_RECEIPT.json")
        try link("brew/bin/\(name)", to: "\(keg)/bin/\(name)")
    }

    func installUvTool(_ name: String, command: String, version: String) throws {
        let folder = "home/.local/share/uv/tools/\(name)"
        try executable("\(folder)/bin/\(command)")
        try files.write("""
        [tool]
        requirements = [{ name = "\(name)" }]
        entrypoints = [{ name = "\(command)", install-path = "/x", from = "\(name)" }]
        """, to: "\(folder)/uv-receipt.toml")
        let packages = "\(folder)/lib/python3.13/site-packages"
        try files.write("", to: "\(packages)/docs_tool-\(version).dist-info/METADATA")
        try files.write("", to: "\(packages)/other-9.0.0.dist-info/METADATA")
        try link("home/.local/bin/\(command)", to: "\(folder)/bin/\(command)")
    }

    private func executable(_ path: String) throws {
        try files.write("#!/bin/sh\n", to: path)
        try files.setPermissions(0o755, at: path)
    }

    private func link(_ path: String, to target: String) throws {
        try? files.remove(path)
        try files.link(path, to: files.home.appending(path: target))
    }
}

private struct FakeProcesses: ProcessInspecting {
    let mac: ServerMac
    let paths: [String]

    func userProcesses() -> [CleanupProcess] {
        mac.asked.withLock { $0.append("processes") }
        return paths.map { CleanupProcess(pid: 1, name: "docs-server", executablePath: $0, arguments: []) }
    }

    func bootTime() -> Date { Date(timeIntervalSince1970: 0) }
}
