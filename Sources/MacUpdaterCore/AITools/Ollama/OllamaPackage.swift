import Foundation

/// A copy of Ollama that Homebrew installed, and so the row „Aktualizacje” keeps for it.
public struct OllamaPackage: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case formula, cask
    }

    private static let formula = "ollama"
    private static let cask = "ollama-app"
    private static let bundleIdentifier = "com.electron.ollama"

    public let kind: Kind
    public let name: String
    /// What lies on the disk, which may differ from what runs now.
    public let version: String?

    public init(kind: Kind, name: String, version: String?) {
        self.kind = kind
        self.name = name
        self.version = version
    }

    /// The key of that row, whether or not the package is out of date now.
    public var updateKey: String {
        UpdatePlanner.key(name: name, kind: kind == .formula ? .formula : .cask)
    }

    /// Reads Homebrew's own links. Nothing is run.
    public static func installed(brewPrefix: URL?) -> [OllamaPackage] {
        let disk = LiveCleanupFileSystem()
        guard let brewPrefix, let prefix = try? disk.realpath(brewPrefix) else { return [] }
        return [installedFormula(prefix, disk), installedCask(prefix, disk)].compactMap { $0 }
    }

    // MARK: - Private

    private static func installedFormula(_ prefix: URL, _ disk: LiveCleanupFileSystem) -> OllamaPackage? {
        let cellar = CleanupPathText.components(of: prefix.appending(path: "Cellar/\(formula)").path)
        guard let program = try? disk.realpath(prefix.appending(path: "opt/\(formula)/bin/ollama")),
              let entry = try? disk.entry(at: program), entry.kind == .file, entry.isExecutable else { return nil }
        let place = CleanupPathText.components(of: program.path)
        guard place.count > cellar.count + 1, place.starts(with: cellar) else { return nil }
        return OllamaPackage(kind: .formula, name: formula, version: place[cellar.count])
    }

    /// The app updates itself, so its bundle and not the folder of the cask tells the version.
    private static func installedCask(_ prefix: URL, _ disk: LiveCleanupFileSystem) -> OllamaPackage? {
        let versions = (try? disk.contents(of: prefix.appending(path: "Caskroom/\(cask)"))) ?? []
        for version in versions where version.kind == .directory {
            guard let app = try? disk.realpath(version.url.appending(path: "Ollama.app")) else { continue }
            let files = ClaudeProfileFiles(root: app)
            guard let data = try? files.read("Contents/Info.plist", in: files.folder(at: app.path)),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  info["CFBundleIdentifier"] as? String == bundleIdentifier else { continue }
            return OllamaPackage(kind: .cask, name: cask, version: info["CFBundleShortVersionString"] as? String)
        }
        return nil
    }
}
