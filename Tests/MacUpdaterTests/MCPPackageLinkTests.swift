import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("Package of a permanently installed MCP server")
struct MCPPackageLinkTests {
    // MARK: - confirmed

    @Test func aGlobalNpmPackageIsLinkedByItsPathAndItsManifest() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installNpm("@example/docs-server", command: "docs-server")

        let link = mac.link("npm/bin/docs-server")

        #expect(link == .package(.npm("@example/docs-server")))
        #expect(link?.key == "n:@example/docs-server")
    }

    @Test(arguments: [("homebrew/core", "f:docs-server"), ("someone/tools", "f:someone/tools/docs-server")])
    func aFormulaIsLinkedUnderTheNameHomebrewListsItBy(tap: String, key: String) throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installFormula("docs-server", tap: tap)

        let link = mac.link("brew/bin/docs-server")

        #expect(link?.key == key)
        guard case .package(let package) = link else { return }
        #expect(package.name == "docs-server", "a tap can be a private repository")
    }

    @Test func aCaskIsLinkedWhenItsRecordNamesIt() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installCask("docs-app", command: "docs-server")

        #expect(mac.link("brew/bin/docs-server")?.key == "c:docs-app")
    }

    @Test func aUvToolIsLinkedAndHasNoUpdateKey() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installUvTool("docs-tool", command: "docs-server")

        let link = mac.link("home/.local/bin/docs-server")

        #expect(link == .package(.uvTool("docs-tool")))
        #expect(link?.key == nil)
    }

    // MARK: - not confirmed

    @Test(arguments: [
        #"{ "name": "docs-server-fork", "bin": { "docs-server": "cli" } }"#,
        #"{ "name": "docs-server", "bin": { "docs-server": "other" } }"#,
        #"{ "name": "docs-server", "bin": { "other": "cli" } }"#,
        #"{ "name": "docs-server" }"#,
        "damaged",
    ])
    func anNpmPlaceWhoseManifestSaysOtherwiseIsNotConfirmed(manifest: String) throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installNpm("docs-server", command: "docs-server")
        try mac.files.write(manifest, to: "npm/lib/node_modules/docs-server/package.json")

        #expect(mac.link("npm/bin/docs-server") == AIToolsMCPPackageLink.none(.packageNotConfirmed))
    }

    @Test func aHomebrewPlaceWithoutTheRecordsOfThatPackageIsNotConfirmed() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installFormula("docs-server", tap: "homebrew/core")
        try mac.files.remove("brew/Cellar/docs-server/1.0.0/.brew")
        #expect(mac.link("brew/bin/docs-server") == AIToolsMCPPackageLink.none(.packageNotConfirmed))

        try mac.installCask("docs-app", command: "docs-tool")
        try mac.files.remove("brew/Caskroom/docs-app/.metadata")
        #expect(mac.link("brew/bin/docs-tool") == AIToolsMCPPackageLink.none(.packageNotConfirmed))
    }

    @Test(arguments: [
        ("other-tool", "docs-server", "docs-tool"),
        ("docs-tool", "other", "docs-tool"),
        ("docs-tool", "docs-server", "other-tool"),
    ])
    func aUvReceiptThatNamesAnotherToolOrCommandConfirmsNothing(tool: String, command: String, from: String) throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installUvTool("docs-tool", command: "docs-server")
        try mac.writeReceipt(of: "docs-tool", naming: tool, command: command, from: from)

        #expect(mac.link("home/.local/bin/docs-server") == AIToolsMCPPackageLink.none(.packageNotConfirmed))
    }

    @Test func aProgramThatOnlySharesItsNameWithAPackageIsNotLinked() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installNpm("docs-server", command: "docs-server")
        try mac.installFormula("docs-server", tap: "homebrew/core")
        try mac.executable("home/bin/docs-server")

        #expect(mac.link("home/bin/docs-server") == AIToolsMCPPackageLink.none(.unknownInstaller))
    }

    @Test func aPackageOfAnotherNpmIsNotTheOneWegaUpdates() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installNpm("docs-server", command: "docs-server")

        #expect(mac.link("npm/bin/docs-server", npmPrefix: "other") == AIToolsMCPPackageLink.none(.anotherNpm))
        #expect(mac.link("npm/bin/docs-server", npmPrefix: nil) == AIToolsMCPPackageLink.none(.anotherNpm))
    }

    /// A runner takes its own copy for the run, also when a global package has the same name.
    @Test(arguments: ["docs-server@1.2", "docs-server@1.2.3", "docs-server"])
    func whatNpxRunsIsNeverAGlobalPackage(target: String) throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installNpm("docs-server", command: "docs-server")
        try mac.installNpm("npm", command: "npx")
        let server = AIToolsMCPServer(
            name: "docs", client: .codex, scope: .user, plugin: nil,
            launch: .command(program: "npx", target: target),
            programPlace: AIToolsMCPProgramPlace(command: mac.path("npm/bin/npx"), hasOwnSearchPath: false)
        )

        #expect(mac.linker().link(for: server) == nil)
    }

    @Test func aPluginsServerIsNotLinked() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installNpm("docs-server", command: "docs-server")
        let server = AIToolsMCPServer(
            name: "docs", client: .codex, scope: .user, plugin: AIToolsPlanSamples.identity(),
            launch: .command(program: "docs-server", target: nil),
            programPlace: AIToolsMCPProgramPlace(command: mac.path("npm/bin/docs-server"), hasOwnSearchPath: false)
        )

        #expect(mac.linker().link(for: server) == nil)
    }

    // MARK: - which copy runs

    @Test func aBareNameIsTheFirstCopyInPath() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installNpm("docs-server", command: "docs-server")
        try mac.executable("home/bin/docs-server")

        #expect(mac.link(name: "docs-server", searchPath: ["home/none", "npm/bin", "home/bin"])?.key == "n:docs-server")
        #expect(mac.link(name: "docs-server", searchPath: ["home/bin", "npm/bin"]) == AIToolsMCPPackageLink.none(.unknownInstaller))
        #expect(mac.link(name: "docs-server", searchPath: ["home/none"]) == AIToolsMCPPackageLink.none(.programMissing))
    }

    @Test func aCopyThatCannotBeToldIsNotGuessed() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installNpm("docs-server", command: "docs-server")
        let unknown = AIToolsMCPPackageLink.none(.placeNotEstablished)

        #expect(mac.link(name: "docs-server", searchPath: nil) == unknown)
        #expect(mac.link(name: "docs-server", searchPath: ["home/Documents/bin", "npm/bin"]) == unknown)
        #expect(mac.link(name: "docs-server", searchPath: ["npm/bin"], hasOwnSearchPath: true) == unknown)
        #expect(mac.link(name: "./docs-server", searchPath: ["npm/bin"]) == unknown)
        #expect(mac.link(name: "${BIN}/docs-server", searchPath: ["npm/bin"]) == unknown)
    }

    @Test func aShimBelongsToItsVersionManager() throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.executable("home/.asdf/shims/docs-server")

        #expect(mac.link("home/.asdf/shims/docs-server") == AIToolsMCPPackageLink.none(.versionManager))
    }

    // MARK: - from the configuration

    @Test func anInstalledServerIsLinkedFromTheConfigurationWhichStaysAsItWas() async throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        try mac.installNpm("docs-server", command: "docs-server")
        let command = mac.path("npm/bin/docs-server")
        try mac.files.write(
            "{ \"mcpServers\": { \"own\": { \"command\": \"\(command)\" }, \"set\": { \"command\": \"docs-server\", \"env\": { \"PATH\": \"/x\" } } } }",
            to: "home/.claude.json"
        )
        try mac.files.write("[mcp_servers.set]\ncommand = \"docs-server\"\nenv = { PATH = \"/x\" }\n", to: "home/.codex/config.toml")
        let before = mac.files.fingerprint()
        let reader = MCPConfigReader(home: mac.url("home"), system: mac.url("system"))
        let linker = mac.linker(searchPath: ["npm/bin"])

        let claude = await reader.claudeCode(project: nil).servers.map(linker.link)
        let codex = await reader.codex(project: nil, plugins: []).servers.map(linker.link)

        #expect(claude == [.package(.npm("docs-server")), AIToolsMCPPackageLink.none(.placeNotEstablished)])
        #expect(codex == [AIToolsMCPPackageLink.none(.placeNotEstablished)])
        #expect(mac.files.fingerprint() == before)
    }

    @Test func theFolderOfAProgramIsInNoDescription() async throws {
        let mac = try LinkedMac()
        defer { mac.remove() }
        let marker = "MARKER-7f3a"
        try mac.files.write(
            """
            { "mcpServers": {
              "own": { "command": "/srv/\(marker)/docs-server", "args": ["\(marker)"], "env": { "PATH": "\(marker)", "\(marker)": "x" } },
              "https://\(marker)@example.com/x": { "command": "docs-server" }
            } }
            """,
            to: "home/.claude.json"
        )

        let reading = await MCPConfigReader(home: mac.url("home"), system: mac.url("system")).claudeCode(project: nil)

        #expect(reading.servers.map(\.name) == ["own"])
        #expect(reading.files.first?.state == .incomplete)
        let server = try #require(reading.servers.first)
        let place = try #require(server.programPlace)
        #expect(place.kind == .path("/srv/\(marker)/docs-server"), "the path is known, only not shown")
        for value in [reading, server, place, Optional(place) as Any] {
            var dumped = ""
            dump(value, to: &dumped)
            #expect(!(dumped + String(describing: value) + String(reflecting: value) + "\(value)").contains(marker))
        }
    }

    // MARK: - npm prefix

    @Test(arguments: [("/opt/npm\n", Int32(0), "/opt/npm"), ("npm warn\n/opt/npm\n", 0, nil), ("", 0, nil), ("/opt/npm\n", 1, nil)])
    func onlyAPlainAnswerOfNpmIsItsPrefix(output: String, exitCode: Int32, expected: String?) async {
        let runner = StubNpm(result: ProcessResult(exitCode: exitCode, stdout: output, stderr: ""))
        let prefix = MCPPackageLinkNpmPrefix(runner: runner, locate: { URL(filePath: "/opt/npm/bin/npm") })

        #expect(await prefix.read()?.path == expected)
    }
}

private struct StubNpm: ProcessRunning {
    let result: ProcessResult

    func run(_ request: ProcessRequest) async throws -> ProcessResult { result }

    func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

private extension AIToolsMCPPackageLink {
    var key: String? {
        if case .package(let package) = self { package.updateKey } else { nil }
    }
}

private struct LinkedMac {
    let files: ClaudeProfileFixture

    init() throws {
        files = try ClaudeProfileFixture("mcp-link")
        try files.write("", to: "home/.keep")
    }

    func remove() { files.tearDown() }

    func url(_ path: String) -> URL { files.home.appending(path: path) }

    func path(_ path: String) -> String { url(path).path }

    func executable(_ path: String) throws {
        try files.write("#!/bin/sh\n", to: path)
        try files.setPermissions(0o755, at: path)
    }

    func installNpm(_ package: String, command: String) throws {
        let folder = "npm/lib/node_modules/\(package)"
        try executable("\(folder)/cli")
        try files.write("{ \"name\": \"\(package)\", \"version\": \"1.0.0\", \"bin\": { \"\(command)\": \"./cli\" } }", to: "\(folder)/package.json")
        try files.link("npm/bin/\(command)", to: url("\(folder)/cli"))
    }

    func installFormula(_ name: String, tap: String) throws {
        let keg = "brew/Cellar/\(name)/1.0.0"
        try executable("\(keg)/bin/\(name)")
        try files.write("", to: "\(keg)/.brew/\(name).rb")
        try files.write("{ \"source\": { \"tap\": \"\(tap)\" } }", to: "\(keg)/INSTALL_RECEIPT.json")
        try files.link("brew/bin/\(name)", to: url("\(keg)/bin/\(name)"))
    }

    func installCask(_ token: String, command: String) throws {
        let room = "brew/Caskroom/\(token)"
        try executable("\(room)/1.0.0/\(command)")
        try files.write("{}", to: "\(room)/.metadata/1.0.0/20260101000000.000/Casks/\(token).json")
        try files.link("brew/bin/\(command)", to: url("\(room)/1.0.0/\(command)"))
    }

    func installUvTool(_ name: String, command: String) throws {
        let program = "home/.local/share/uv/tools/\(name)/bin/\(command)"
        try executable(program)
        try writeReceipt(of: name, naming: name, command: command, from: name)
        try files.link("home/.local/bin/\(command)", to: url(program))
    }

    /// The form uv 0.14.0 writes.
    func writeReceipt(of folder: String, naming tool: String, command: String, from: String) throws {
        try files.write(
            """
            [tool]
            requirements = [{ name = "\(tool)" }]
            python = "3.13"
            entrypoints = [
                { name = "\(command)", install-path = "\(path("home/.local/bin/\(command)"))", from = "\(from)" },
            ]

            [tool.options]
            exclude-newer = 2026-01-01T00:00:00Z
            """,
            to: "home/.local/share/uv/tools/\(folder)/uv-receipt.toml"
        )
    }

    func linker(npmPrefix: String? = "npm", searchPath: [String]? = nil) -> MCPPackageLinker {
        MCPPackageLinker(
            home: url("home"), brewPrefix: url("brew"), npmPrefix: npmPrefix.map(url), searchPath: searchPath?.map(path)
        )
    }

    func link(_ program: String, npmPrefix: String? = "npm") -> AIToolsMCPPackageLink? {
        linker(npmPrefix: npmPrefix).link(for: Self.server(command: path(program)))
    }

    func link(name: String, searchPath: [String]?, hasOwnSearchPath: Bool = false) -> AIToolsMCPPackageLink? {
        linker(searchPath: searchPath).link(for: Self.server(command: name, hasOwnSearchPath: hasOwnSearchPath))
    }

    private static func server(command: String, hasOwnSearchPath: Bool = false) -> AIToolsMCPServer {
        AIToolsMCPServer(
            name: "docs", client: .codex, scope: .user, plugin: nil,
            launch: .command(program: CleanupPathText.components(of: command).last ?? "", target: nil),
            programPlace: AIToolsMCPProgramPlace(command: command, hasOwnSearchPath: hasOwnSearchPath)
        )
    }
}
