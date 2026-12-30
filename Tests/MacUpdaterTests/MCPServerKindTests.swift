import MacUpdaterCore
import Testing

@Suite("MCP servers by launch kind")
struct MCPServerKindTests {

    private static func kind(
        _ launch: AIToolsMCPLaunch?,
        plugin: AIToolsPluginIdentity? = nil
    ) -> AIToolsMCPServerKind {
        AIToolsMCPServerKind(AIToolsMCPServer(
            name: "docs", client: .claudeCode, scope: .user, plugin: plugin, launch: launch
        ))
    }

    @Test(arguments: [
        ("npx", "server@1.2.3", "server", "1.2.3"),
        ("npx", "@scope/server@1.2.3-beta.1", "@scope/server", "1.2.3-beta.1"),
        ("bunx", "server@0.4.0", "server", "0.4.0"),
        ("pnpm", "server@2.0.0+build.5", "server", "2.0.0+build.5"),
        ("uvx", "server==1.2.3", "server", "1.2.3"),
        ("uvx", "server[cli]==2024.1", "server", "2024.1"),
        ("uvx", "server@1.0.0rc1", "server", "1.0.0rc1"),
        ("uv", "server==0.6.0", "server", "0.6.0"),
    ])
    func anExactVersionIsAPin(program: String, target: String, package: String, version: String) {
        let kind = Self.kind(.command(program: program, target: target))

        #expect(kind.install == .temporaryPackage(name: package, version: version))
        #expect(kind.transport == .stdio)
        #expect(kind.updateReason == .versionSetInConfiguration)
    }

    @Test(arguments: [
        ("npx", "server", "server"),
        ("npx", "@scope/server", "@scope/server"),
        ("npx", "server@latest", "server"),
        ("npx", "server@^1.2.3", "server"),
        ("npx", "server@1.2", "server"),
        ("npx", "server@1.x", "server"),
        ("yarn", "@scope/server@next", "@scope/server"),
        ("uvx", "server", "server"),
        ("uvx", "server@latest", "server"),
        ("uvx", "server>=1.2.3", "server"),
        ("uvx", "server~=1.2", "server"),
        ("uvx", "server==1.2.*", "server"),
        ("uvx", "server==1.2,<2", "server"),
    ])
    func aTagOrARangeIsNotAPin(program: String, target: String, package: String) {
        let kind = Self.kind(.command(program: program, target: target))

        #expect(kind.install == .temporaryPackage(name: package, version: nil))
        #expect(kind.updateReason == .versionChosenAtStart)
    }

    @Test(arguments: [
        ("npx", "git+https://example.invalid/server.git@v1"),
        ("npx", "github:someone/server"),
        ("npx", "someone/server"),
        ("npx", "https://example.invalid/server.tgz"),
        ("uvx", "git+https://example.invalid/server"),
        ("npx", "${PACKAGE}"),
        // `uv run` names a command of a local project the same way `uv tool run` names a package.
        ("uv", "server"),
    ])
    func whatIsNotARegistryPackageIsNotEstablished(program: String, target: String) {
        #expect(Self.kind(.command(program: program, target: target)).install == .notEstablished)
    }

    @Test(arguments: [
        ("node", "server.js"),
        ("python3", "server_module"),
        ("python3.12", "/opt/tools/server.py"),
        ("bash", "start.sh"),
        ("uv", "server.py"),
        ("npx", "./server"),
        ("uvx", "/opt/tools/server"),
        ("server.sh", nil),
        ("index.mjs", nil),
    ])
    func aScriptOrALocalFolderIsTheUsersOwn(program: String, target: String?) {
        let kind = Self.kind(.command(program: program, target: target))

        #expect(kind.install == .ownScript)
        #expect(kind.updateReason == .ownScript)
    }

    @Test func anotherProgramIsALocalOneOfUnknownInstall() {
        let kind = Self.kind(.command(program: "docs-server", target: nil))

        #expect(kind.install == .localProgram)
        #expect(kind.transport == .stdio)
        #expect(kind.updateReason == .installUnknown)
    }

    /// A wrapper or a launcher without a known target hides what runs.
    @Test(arguments: ["npx", "uvx", "uv", "npm", "node", "python", "sh", "zsh", "env", "docker", "pipx", "mise", "op", "java", "${TOOL}", ""])
    func aHiddenPayloadIsNotEstablished(program: String) {
        let kind = Self.kind(.command(program: program, target: nil))

        #expect(kind.install == .notEstablished)
        #expect(kind.updateReason == .notEstablished)
    }

    /// A tag of an image can move, and there is no kind for images.
    @Test func aContainerImageIsNotEstablished() {
        let kind = Self.kind(.command(program: "docker", target: "registry.invalid/server:1.2.3"))

        #expect(kind.install == .notEstablished)
    }

    @Test func aRemoteServerIsManagedOutsideThisMac() {
        let kind = Self.kind(.remote(host: "mcp.example.invalid"))

        #expect(kind.install == .remoteService)
        #expect(kind.transport == .remote)
        #expect(kind.updateReason == .runsElsewhere)
    }

    @Test(arguments: ["localhost", "LocalHost", "docs.localhost", "127.0.0.1", "0.0.0.0", "::1", "[::1]", "${HOST}", nil])
    func anAddressOfThisMacOrAnUnknownOneIsNotAServiceElsewhere(host: String?) {
        let kind = Self.kind(.remote(host: host))

        #expect(kind.install == .notEstablished)
        #expect(kind.transport == .remote)
    }

    @Test(arguments: [
        (AIToolsMCPLaunch?.some(.command(program: "npx", target: "server@1.2.3")), AIToolsMCPTransport.stdio),
        (.remote(host: "mcp.example.invalid"), .remote),
        (nil, .unknown),
    ])
    func aPluginsServerPointsToThePluginWhateverItsLaunch(
        launch: AIToolsMCPLaunch?,
        transport: AIToolsMCPTransport
    ) {
        let plugin = AIToolsPlanSamples.identity()

        let kind = Self.kind(launch, plugin: plugin)

        #expect(kind.install == .plugin(plugin))
        #expect(kind.transport == transport)
        #expect(kind.updateReason == .comesWithPlugin)
    }

    @Test func aServerWithoutALaunchIsNotEstablished() {
        let kind = Self.kind(nil)

        #expect(kind.install == .notEstablished)
        #expect(kind.transport == .unknown)
    }
}
