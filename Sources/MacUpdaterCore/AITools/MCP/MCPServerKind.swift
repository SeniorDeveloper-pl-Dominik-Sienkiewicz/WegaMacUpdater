/// How a server is talked to. It says nothing about who installs or updates it.
public enum AIToolsMCPTransport: Equatable, Sendable {
    case stdio, remote, unknown
}

/// Who is responsible for what the server runs.
public enum AIToolsMCPInstall: Equatable, Sendable {
    case plugin(AIToolsPluginIdentity)
    /// A service at an address away from this Mac.
    case remoteService
    /// A registry package that a runner such as `npx` or `uvx` takes for the run. `version` is the
    /// exact one the configuration asks for, `nil` when the runner chooses.
    case temporaryPackage(name: String, version: String?)
    case ownScript
    case localProgram
    case notEstablished
}

/// Why Wega can or cannot update a server. None of them lets it: only `MCPPackageLinker` can confirm
/// a package, and that package is updated and counted in „Aktualizacje”, never as a server.
public enum AIToolsMCPUpdateReason: Equatable, Sendable {
    case comesWithPlugin
    case runsElsewhere
    case versionSetInConfiguration
    case versionChosenAtStart
    case ownScript
    case installUnknown
    case notEstablished
}

public struct AIToolsMCPServerKind: Equatable, Sendable {
    public let transport: AIToolsMCPTransport
    public let install: AIToolsMCPInstall

    public init(_ server: AIToolsMCPServer) {
        transport = switch server.launch {
        case .command: .stdio
        case .remote: .remote
        case nil: .unknown
        }
        install = if let plugin = server.plugin {
            .plugin(plugin)
        } else {
            switch server.launch {
            case .command(let program, let target): Self.install(program: program, target: target)
            case .remote(let host): Self.isElsewhere(host) ? .remoteService : .notEstablished
            case nil: .notEstablished
            }
        }
    }

    public var updateReason: AIToolsMCPUpdateReason {
        switch install {
        case .plugin: .comesWithPlugin
        case .remoteService: .runsElsewhere
        case .temporaryPackage(_, .some): .versionSetInConfiguration
        case .temporaryPackage(_, nil): .versionChosenAtStart
        case .ownScript: .ownScript
        case .localProgram: .installUnknown
        case .notEstablished: .notEstablished
        }
    }
}

private extension AIToolsMCPServerKind {
    static let npmRunners: Set = ["npx", "npm", "bunx", "pnpm", "yarn"]
    static let interpreters: Set = ["node", "deno", "bun", "ruby", "perl", "sh", "bash", "zsh"]
    /// What these run is in an argument or an image that the model does not hold.
    static let wrappers: Set = [
        "env", "docker", "podman", "pipx", "mise", "asdf", "volta", "fnm", "nvm", "corepack", "op", "doppler",
        "dotenvx", "poetry", "pdm", "hatch", "rye", "conda", "cargo", "go", "dotnet", "java", "xcrun", "sudo",
        "nohup", "caffeinate", "arch",
    ]
    static let scriptEndings = [".js", ".mjs", ".cjs", ".ts", ".py", ".rb", ".sh"]

    static func install(program: String, target: String?) -> AIToolsMCPInstall {
        if program.isEmpty || program.contains("$") || wrappers.contains(program) { return .notEstablished }
        if npmRunners.contains(program) { return target.map { fetched($0, by: npmPackage) } ?? .notEstablished }
        if program == "uvx" { return target.map { fetched($0, by: pythonPackage) } ?? .notEstablished }
        if program == "uv" { return uvInstall(target) }
        if interpreters.contains(program) || isPython(program) {
            guard let target, !target.contains("://"), !target.contains("$") else { return .notEstablished }
            return .ownScript
        }
        return isScript(program) ? .ownScript : .localProgram
    }

    static func fetched(_ target: String, by package: (String) -> AIToolsMCPInstall?) -> AIToolsMCPInstall {
        AIToolsPathText.isPath(target) || target.hasPrefix(".") ? .ownScript : package(target) ?? .notEstablished
    }

    /// Without a version `uv run server` and `uv tool run server` look the same here.
    static func uvInstall(_ target: String?) -> AIToolsMCPInstall {
        guard let target else { return .notEstablished }
        if isScript(target) || AIToolsPathText.isPath(target) { return .ownScript }
        guard target.contains("==") || target.contains("@") else { return .notEstablished }
        return pythonPackage(target) ?? .notEstablished
    }

    static func npmPackage(_ target: String) -> AIToolsMCPInstall? {
        let pattern = /((?:@[A-Za-z0-9._~-]+\/)?[A-Za-z0-9._~-]+)(?:@(.+))?/
        guard let match = target.wholeMatch(of: pattern) else { return nil }
        let exact = /\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?/
        let version = match.2.flatMap { $0.wholeMatch(of: exact) == nil ? nil : String($0) }
        return .temporaryPackage(name: String(match.1), version: version)
    }

    static func pythonPackage(_ target: String) -> AIToolsMCPInstall? {
        let pattern = /([A-Za-z0-9._-]+)(?:\[[A-Za-z0-9._,-]+\])?((?:@|==|>=|<=|~=|!=|>|<).+)?/
        guard let match = target.wholeMatch(of: pattern) else { return nil }
        let exact = /(?:@|==)(\d+(?:\.\d+)*(?:(?:a|b|rc)\d+)?(?:\.post\d+)?(?:\.dev\d+)?)/
        let version = match.2.flatMap { $0.wholeMatch(of: exact).map { String($0.1) } }
        return .temporaryPackage(name: String(match.1), version: version)
    }

    static func isPython(_ program: String) -> Bool {
        program.wholeMatch(of: /python(\d+(\.\d+)*)?/) != nil
    }

    static func isScript(_ text: String) -> Bool {
        scriptEndings.contains { text.lowercased().hasSuffix($0) }
    }

    static func isElsewhere(_ host: String?) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty, !host.contains("$") else { return false }
        if ["localhost", "0.0.0.0", "::1", "[::1]"].contains(host) || host.hasSuffix(".localhost") { return false }
        return !(host.hasPrefix("127.") && host.allSatisfy { $0.isNumber || $0 == "." })
    }
}
