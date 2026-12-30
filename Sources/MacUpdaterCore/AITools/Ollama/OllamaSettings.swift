import Foundation
import Network

/// Where Wega may ask Ollama.
public enum OllamaAddress: Equatable, Sendable {
    /// On the loopback interface.
    case thisMac(URL)
    /// Ollama is set to an address that Wega does not ask.
    case elsewhere
    /// The setting could not be read, so no address may be assumed.
    case unreadable
}

/// Where Ollama's own settings say that it answers and keeps its models, as far as this Mac tells
/// Wega. The values are never logged or shown.
public struct OllamaSettings: Equatable, Sendable {
    private static let hostName = "OLLAMA_HOST"
    private static let modelsName = "OLLAMA_MODELS"

    public let address: OllamaAddress
    /// Where the models may be. None of them is certain: the server's own environment is not read.
    /// Empty when the setting could not be read.
    public let modelsFolders: [URL]

    public init(address: OllamaAddress, modelsFolders: [URL]) {
        self.address = address
        self.modelsFolders = modelsFolders
    }

    public static func live() async -> OllamaSettings {
        await read(
            home: FileManager.default.homeDirectoryForCurrentUser,
            environment: ProcessInfo.processInfo.environment, runner: ProcessRunner()
        )
    }

    /// Ollama's documentation has the settings of its app put into launchd's environment of the user.
    /// That comes first: Wega's own holds what launchd had when Wega started.
    public static func read(
        home: URL, environment: [String: String], runner: any ProcessRunning
    ) async -> OllamaSettings {
        func value(of name: String) async throws -> String? {
            try await launchdValue(of: name, runner: runner) ?? plain(environment[name])
        }
        var address = OllamaAddress.unreadable
        if let host = try? await value(of: hostName) ?? "" {
            address = Self.address(host: host).map(OllamaAddress.thisMac) ?? .elsewhere
        }
        // Without this setting an old copy in the usual folder could not be told from the real one.
        guard let models = try? await value(of: modelsName) ?? "" else {
            return OllamaSettings(address: address, modelsFolders: [])
        }
        var folders: [URL] = []
        for folder in [models, ""].compactMap({ OllamaTransferCost.modelsFolder(home: home, environment: [modelsName: $0]) })
        where !folders.contains(folder) {
            folders.append(folder)
        }
        return OllamaSettings(address: address, modelsFolders: folders)
    }

    /// Reads the text the way Ollama does; `nil` unless it leads to this Mac over plain HTTP.
    static func address(host setting: String) -> URL? {
        var rest = setting[...]
        var defaultPort = 11434
        if let mark = setting.firstRange(of: "://") {
            guard setting[..<mark.lowerBound] == "http" else { return nil }
            rest = setting[mark.upperBound...]
            defaultPort = 80
        }
        let parts = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count < 2 || parts[1].isEmpty else { return nil }
        let (name, portText) = split(String(parts.first ?? ""))
        // Ollama takes its default for a port that is no port.
        let port = portText.flatMap { Int($0) }.flatMap { (0...65535).contains($0) ? $0 : nil } ?? defaultPort
        guard let host = loopback(name) else { return nil }
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = port
        return components.url
    }

    /// Ollama removes the quotes that a shell or a property list may have left around a value.
    static func plain(_ value: String?) -> String? {
        let text = value?.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: ["\"", "'"])
        return text?.isEmpty == false ? text : nil
    }

    // MARK: - Private

    private static func split(_ text: String) -> (host: String, port: String?) {
        let whole = (text.trimmingCharacters(in: ["[", "]"]), String?.none)
        guard let colon = text.lastIndex(of: ":") else { return whole }
        let host = text[..<colon]
        let isBracketed = host.hasPrefix("[") && host.hasSuffix("]")
        guard isBracketed || !host.contains(":") else { return whole }
        return (isBracketed ? String(host.dropFirst().dropLast()) : String(host), String(text[text.index(after: colon)...]))
    }

    /// A server that listens on every address of this Mac answers on the loopback one too.
    private static func loopback(_ host: String) -> String? {
        if ["", "0.0.0.0", "127.0.0.1", "localhost"].contains(host.lowercased()) { return "127.0.0.1" }
        guard let address = IPv6Address(host), address.isLoopback || address.isAny else { return nil }
        return "[::1]"
    }

    private struct Unreadable: Error {}

    /// `nil` when launchd has no such setting, which it says with success and no text.
    private static func launchdValue(of name: String, runner: any ProcessRunning) async throws -> String? {
        var request = ProcessRequest(
            executableURL: SystemPaths.launchctl, arguments: ["getenv", name],
            inheritParentEnvironment: false, timeouts: .quick
        )
        request.standardInput = .nullDevice
        request.outputLogging = .suppressed
        do {
            let result = try await runner.run(request)
            guard result.exitCode == 0 else { throw Unreadable() }
            return plain(result.stdout)
        } catch {
            WegaLog.warning(.app, "A setting of Ollama could not be read from launchd: \(type(of: error))")
            throw error
        }
    }
}
