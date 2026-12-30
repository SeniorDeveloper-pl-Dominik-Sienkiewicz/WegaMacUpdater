import Foundation

/// The servers of one file. Nothing else that the file holds outlives the decoding.
struct MCPConfigContent: Equatable {
    struct Server: Equatable {
        let name: String
        let launch: AIToolsMCPLaunch?
        let programPlace: AIToolsMCPProgramPlace?
    }

    private(set) var servers: [Server] = []
    private(set) var state: MCPConfigState

    init(state: MCPConfigState) {
        self.state = state
    }

    /// By name. One whose name is a path of this Mac or an address is left out.
    private init(_ entries: [String: MCPConfigEntry?], for client: MCPConfigEntry.Client) {
        let named = entries.filter { !AIToolsPathText.isPath($0.key) && !$0.key.contains("://") }.sorted { $0.key < $1.key }
        servers = named.map {
            Server(name: $0.key, launch: $0.value?.launch(for: client), programPlace: $0.value?.programPlace)
        }
        state = named.count == entries.count ? .read : .incomplete
    }

    static func codex(_ data: Data) -> Self {
        guard let document = CodexConfigFile.decode(data) else { return Self(state: .damaged) }
        guard let table = document["mcp_servers"] else { return Self(state: .read) }
        guard let servers = table.fields else { return Self(state: .incomplete) }
        return Self(servers.mapValues { MCPConfigEntry($0) }, for: .codex)
    }

    /// `isServerFile` is for a file that holds servers and nothing else. Codex accepts one there that
    /// has no `mcpServers` around them; for another client their absence says that something is unknown.
    static func json(_ data: Data, for client: MCPConfigEntry.Client, isServerFile: Bool) -> Self {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = client == .geminiCLI // its settings may hold comments
        guard let document = try? decoder.decode(Document.self, from: data) else { return Self(state: .damaged) }
        if document.mcpServers == nil, isServerFile {
            let entries = (try? decoder.decode([String: ClaudeTolerant<MCPConfigEntry>].self, from: data)) ?? [:]
            guard client == .codex else { return Self(state: entries.isEmpty ? .read : .incomplete) }
            let found = entries.compactMapValues(\.value)
            var content = Self(found, for: client)
            if found.count < entries.count { content.state = .incomplete }
            return content
        }
        return Self(document.mcpServers, for: client)
    }

    /// The servers that Claude Code's own file keeps for one project; other projects are left out.
    static func local(of project: String, from data: Data) -> Self {
        guard let document = try? JSONDecoder().decode(Document.self, from: data) else { return Self(state: .damaged) }
        guard let projects = document.projects else { return Self(state: .read) }
        guard let known = projects.value else { return Self(state: .incomplete) }
        guard let entry = known[project] else { return Self(state: .read) }
        guard let found = entry.value else { return Self(state: .incomplete) }
        return Self(found.mcpServers, for: .claudeCode)
    }

    private init(_ declared: Declared?, for client: MCPConfigEntry.Client) {
        switch declared {
        case nil, .path(".mcp.json"), .path("./.mcp.json"): self.init(state: .read)
        case .table(let entries): self.init(entries.mapValues(\.value), for: client)
        case .path, .unknown: self.init(state: .incomplete)
        }
    }

    private struct Document: Decodable {
        let mcpServers: Declared?
        let projects: ClaudeTolerant<[String: ClaudeTolerant<Project>]>?
    }

    private struct Project: Decodable {
        let mcpServers: Declared?
    }

    private enum Declared: Decodable {
        case table([String: ClaudeTolerant<MCPConfigEntry>])
        /// A plugin's manifest can name a file; the one named `.mcp.json` is read anyway.
        case path(String)
        case unknown

        init(from decoder: any Decoder) {
            if let table = try? [String: ClaudeTolerant<MCPConfigEntry>](from: decoder) {
                self = .table(table)
            } else if let path = try? String(from: decoder) {
                self = .path(path)
            } else {
                self = .unknown
            }
        }
    }
}
