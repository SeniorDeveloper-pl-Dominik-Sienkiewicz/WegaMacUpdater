import Foundation

/// Finds the MCP servers that run programs of updated packages and reads what an update left behind.
/// It reads files and, for Homebrew packages, the paths of running programs. It changes nothing, and
/// starts npm only when a server's program may come from an npm package that was asked about.
public struct MCPPackageServers: Sendable {
    public struct Dependencies: Sendable {
        let home: URL
        let configuration: MCPConfigReader
        let brewPrefix: @Sendable () -> URL?
        let npmPrefix: @Sendable () async -> URL?
        let searchPath: @Sendable () -> [String]?
        let processes: any ProcessInspecting

        public init(
            home: URL, configuration: MCPConfigReader, brewPrefix: @escaping @Sendable () -> URL?,
            npmPrefix: @escaping @Sendable () async -> URL?, searchPath: @escaping @Sendable () -> [String]?,
            processes: any ProcessInspecting
        ) {
            self.home = home
            self.configuration = configuration
            self.brewPrefix = brewPrefix
            self.npmPrefix = npmPrefix
            self.searchPath = searchPath
            self.processes = processes
        }
    }

    /// A package that was updated, with the servers it had before, where they are known.
    public struct Update: Sendable {
        let package: AIToolsMCPPackage
        let expectedVersion: String?
        let before: [MCPPackageDependents.Server]

        public init(package: AIToolsMCPPackage, expectedVersion: String?, before: [MCPPackageDependents.Server] = []) {
            self.package = package
            self.expectedVersion = expectedVersion
            self.before = before
        }
    }

    private struct Found {
        let server: AIToolsMCPServer
        let copy: MCPPackageCopy
        let package: AIToolsMCPPackage
    }

    private let dependencies: Dependencies

    public init(_ dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    /// The packages of „Aktualizacje” under `keys` that MCP servers depend on.
    public func dependents(ofPackagesUnder keys: Set<String>) async -> [MCPPackageDependents] {
        let found = await servers { package in package.updateKey.map(keys.contains) ?? false }
        return MCPPackageDependents.groups(of: found.map { ($0.server, .package($0.package)) })
    }

    /// One check for each package that has or had a server.
    public func checks(after updates: [Update]) async -> [MCPPackageUpdateCheck] {
        guard !updates.isEmpty else { return [] }
        let found = await servers { package in updates.contains { $0.package == package } }
        let hasVersionedCopy = found.contains { $0.package.isFromHomebrew }
        let processes = hasVersionedCopy ? dependencies.processes.userProcesses() : []
        return updates.compactMap { update in
            let now = found.filter { $0.package == update.package }
            let servers = now.map { MCPPackageDependents.Server($0.server) }
            let gone = Set(update.before).subtracting(servers)
            guard !now.isEmpty || !gone.isEmpty else { return nil }
            let isOldRunning = now.contains { $0.copy.isRunFromAnotherVersion(of: $0.package, in: processes) }
            return MCPPackageUpdateCheck(
                MCPPackageDependents(package: update.package, servers: servers + gone),
                versions: now.map { $0.copy.version(of: $0.package) } + gone.map { _ in nil },
                expected: update.expectedVersion,
                process: isOldRunning ? .stillOld : .notEstablished
            )
        }
    }

    /// For one package, as after a change of a uv tool. `nil` when no server uses it.
    public func check(after package: AIToolsMCPPackage, expectedVersion: String?) async -> MCPPackageUpdateCheck? {
        await checks(after: [Update(package: package, expectedVersion: expectedVersion)]).first
    }

    // MARK: - Private

    /// Servers that plugins bring are left out by the linker, so Codex's plugins need no reading.
    private func servers(where isWanted: (AIToolsMCPPackage) -> Bool) async -> [Found] {
        let configuration = dependencies.configuration
        let programs = [
            await configuration.claudeCode(project: nil),
            await configuration.codex(project: nil, plugins: []),
            await configuration.geminiCLI(project: nil),
        ].flatMap(\.servers).filter { $0.programPlace != nil }
        guard !programs.isEmpty else { return [] }

        let home = dependencies.home
        let searchPath = dependencies.searchPath()
        let disk = GuardedCleanupFileSystem(
            base: LiveCleanupFileSystem(), guard: ProtectedLocationGuard(home: home, mounts: LiveMountTable())
        )
        let copies = programs.compactMap { server in
            MCPPackageCopy(of: server, searchPath: searchPath, fileSystem: disk).map { (server: server, copy: $0) }
        }
        let needsNpm = copies.contains { $0.copy.npmPackageName.map { isWanted(.npm($0)) } ?? false }
        let linker = MCPPackageLinker(
            home: home, brewPrefix: dependencies.brewPrefix(), npmPrefix: needsNpm ? await dependencies.npmPrefix() : nil,
            searchPath: searchPath, fileSystem: disk
        )
        return copies.compactMap { server, copy in
            guard case .package(let package) = linker.link(for: server), isWanted(package) else { return nil }
            return Found(server: server, copy: copy, package: package)
        }
    }
}

private extension AIToolsMCPPackage {
    var isFromHomebrew: Bool {
        switch self {
        case .homebrewFormula, .homebrewCask: true
        case .npm, .uvTool: false
        }
    }
}
