/// What is known about the MCP servers of a package after that package was updated. The three facts
/// are apart on purpose: a new version on disk says nothing about a server that is already running.
public struct MCPPackageUpdateCheck: Equatable, Sendable {
    public enum Disk: Equatable, Sendable {
        /// Every server's program comes from this version, which is the expected one or a newer one.
        case confirmed(String)
        /// A server's program still comes from this older version.
        case older(String)
        case notConfirmed
    }

    /// There is no case for a new process: finding no old one does not prove that a new one runs.
    public enum ServerProcess: CaseIterable, Equatable, Sendable {
        case stillOld, notEstablished
    }

    /// There is no case for a ready connection: only the client knows that, and it is not asked.
    public enum Connection: CaseIterable, Equatable, Sendable {
        case notReady, notEstablished
    }

    public let package: AIToolsMCPPackage
    public let servers: [MCPPackageDependents.Server]
    public let disk: Disk
    public let process: ServerProcess

    public var connection: Connection { process == .stillOld ? .notReady : .notEstablished }
    public var clients: [AIToolsAgent] { MCPPackageDependents.clients(of: servers) }

    /// `versions` has one entry for each server, `nil` where the version could not be told.
    /// `expected` is the version the update was to bring, `nil` when nobody could tell in advance.
    public init(_ dependents: MCPPackageDependents, versions: [String?], expected: String?, process: ServerProcess) {
        package = dependents.package
        servers = dependents.servers
        disk = Self.disk(versions, expected: expected, of: dependents.package)
        self.process = process
    }

    private static func disk(_ versions: [String?], expected: String?, of package: AIToolsMCPPackage) -> Disk {
        let known = versions.compactMap { AIToolsOperationRecord.versionLabel($0) }
        if let expected, let older = known.first(where: { order($0, expected, of: package) == .orderedAscending }) {
            return .older(older)
        }
        guard let version = known.first, known.count == versions.count, Set(known).count == 1 else { return .notConfirmed }
        guard let expected, version != expected else { return .confirmed(version) }
        return order(version, expected, of: package) == .unknown ? .notConfirmed : .confirmed(version)
    }

    private static func order(_ version: String, _ expected: String, of package: AIToolsMCPPackage) -> VersionOrder {
        if version == expected { return .orderedSame }
        // A Homebrew revision (`_1`) is not ordered by the version comparison.
        guard !version.contains("_"), !expected.contains("_") else { return .unknown }
        let scheme: VersionScheme = if case .npm = package { .semver } else { .buildNumbered }
        return compareVersions(version, expected, scheme: scheme)
    }
}
