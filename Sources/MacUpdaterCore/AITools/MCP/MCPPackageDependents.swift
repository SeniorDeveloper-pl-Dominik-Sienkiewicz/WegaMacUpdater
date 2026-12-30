/// One installed package and every MCP server that runs a program from it: one thing to update,
/// however many clients use it.
public struct MCPPackageDependents: Equatable, Sendable {
    /// A server as the user knows it. What its configuration holds beside the name has no place here.
    public struct Server: Hashable, Sendable {
        public let name: String
        public let client: AIToolsAgent

        public init(name: String, client: AIToolsAgent) {
            self.name = name
            self.client = client
        }

        init(_ server: AIToolsMCPServer) {
            self.init(name: server.name, client: server.client)
        }
    }

    public let package: AIToolsMCPPackage
    /// By name, then by client, each once.
    public let servers: [Server]

    public var clients: [AIToolsAgent] { Self.clients(of: servers) }

    public init(package: AIToolsMCPPackage, servers: [Server]) {
        self.package = package
        self.servers = Set(servers).sorted { ($0.name, $0.client.rawValue) < ($1.name, $1.client.rawValue) }
    }

    /// By the name of the package. A server without a confirmed package belongs to no group.
    public static func groups(
        of links: [(server: AIToolsMCPServer, link: AIToolsMCPPackageLink?)]
    ) -> [MCPPackageDependents] {
        var found: [(package: AIToolsMCPPackage, servers: [Server])] = []
        for (server, link) in links {
            guard case .package(let package) = link else { continue }
            if let index = found.firstIndex(where: { $0.package == package }) {
                found[index].servers.append(Server(server))
            } else {
                found.append((package, [Server(server)]))
            }
        }
        return found.map { MCPPackageDependents(package: $0.package, servers: $0.servers) }
            .sorted { ($0.package.name, $0.package.updateKey ?? "") < ($1.package.name, $1.package.updateKey ?? "") }
    }

    static func clients(of servers: [Server]) -> [AIToolsAgent] {
        AIToolsAgent.allCases.filter { client in servers.contains { $0.client == client } }
    }
}
