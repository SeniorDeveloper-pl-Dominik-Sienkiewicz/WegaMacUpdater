import Foundation

/// Reads the user's extensions of Gemini CLI from `~/.gemini/extensions`. Gemini CLI is never
/// started and nothing is written. Folders left behind by a removed program read the same way.
public struct GeminiExtensionReader: Sendable {
    private static let manifest = "gemini-extension.json"
    private static let installRecord = ".gemini-extension-install.json"
    private static let enablement = "extension-enablement.json"
    private static let depthLimit = 8
    private static let contextNameLimit = 100

    private let home: URL
    /// Rooted at the home folder: a linked extension may lie anywhere in it.
    private let files: ClaudeProfileFiles
    private let protectedLocations: ProtectedLocationGuard

    public init(home: URL) {
        self.init(home: home, protectedLocations: ProtectedLocationGuard(home: home, mounts: LiveMountTable()))
    }

    init(home: URL, protectedLocations: ProtectedLocationGuard) {
        self.home = home
        files = ClaudeProfileFiles(root: home)
        self.protectedLocations = protectedLocations
    }

    public func read() async -> GeminiExtensionOutcome {
        let root: ClaudeProfileFiles.Folder
        let names: [String]
        do throws(ClaudeProfileFiles.Refusal) {
            root = try files.folder(at: home.appending(path: ".gemini/extensions").path)
            names = try files.names(in: root)
        } catch {
            switch error {
            case .missing: return .notFound
            case .noPermission: return .failed(.noPermission)
            case .outside, .notRegular, .tooLarge, .unreadable: return .failed(.damagedData)
            }
        }
        let rules = rules(in: root)
        var extensions: [GeminiExtension] = []
        var listed: Set<String> = []
        var unreadableCount = 0
        // `<name>.lock` is the folder Gemini CLI holds while it installs.
        for name in names.sorted() where !name.hasSuffix(".lock") {
            do throws(ClaudeProfileFiles.Refusal) {
                let folder: ClaudeProfileFiles.Folder
                do throws(ClaudeProfileFiles.Refusal) {
                    folder = try files.folder(name, in: root)
                } catch {
                    // A file beside the extensions, such as the enablement rules.
                    guard error == .missing else { throw error }
                    continue
                }
                guard let found = try found(in: folder, rules: rules), listed.insert(found.name).inserted else {
                    unreadableCount += 1
                    continue
                }
                extensions.append(found)
            } catch {
                unreadableCount += 1
            }
        }
        return .read(GeminiExtensionList(extensions: extensions, unreadableCount: unreadableCount))
    }

    // MARK: - one extension

    private struct InstallRecord: Decodable {
        let type: ClaudeTolerant<String>?
        let source: ClaudeTolerant<String>?
    }

    private struct Manifest: Decodable {
        /// Only how many servers there are is told; their commands, addresses and values are not read.
        struct Server: Decodable {
            init(from decoder: any Decoder) throws {}
        }

        enum ContextNames: Decodable {
            case names([String])

            init(from decoder: any Decoder) throws {
                let value = try decoder.singleValueContainer()
                self = .names(try (try? value.decode(String.self)).map { [$0] } ?? value.decode([String].self))
            }
        }

        let name: String
        let version: String
        let mcpServers: ClaudeTolerant<[String: Server]>?
        let contextFileName: ClaudeTolerant<ContextNames>?
    }

    /// `nil` when the manifest names no extension Gemini CLI would load.
    private func found(
        in folder: ClaudeProfileFiles.Folder,
        rules: [String: [String]]?
    ) throws(ClaudeProfileFiles.Refusal) -> GeminiExtension? {
        let record = decoded(InstallRecord.self, Self.installRecord, in: folder)
        let install: GeminiExtensionInstall = switch record?.type?.value {
        case "git": .git
        case "github-release": .release
        case "local": .localCopy
        case "link": .link
        default: .unknown
        }
        // A linked extension has only its record here; the rest is in the folder it names.
        let content = install == .link ? try linked(record?.source?.value ?? "") : folder
        let data = try files.read(Self.manifest, in: content)
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.name.range(of: #"\A[a-zA-Z0-9-]+\z"#, options: .regularExpression) != nil,
              AIToolsFact.reading(manifest.version) != nil else { return nil }
        return GeminiExtension(
            name: manifest.name,
            version: manifest.version,
            install: install,
            isEnabled: install == .unknown ? nil : rules.flatMap { isEnabled(by: $0[manifest.name] ?? []) },
            contents: contents(of: content, manifest: manifest)
        )
    }

    private func linked(_ path: String) throws(ClaudeProfileFiles.Refusal) -> ClaudeProfileFiles.Folder {
        guard CleanupPathText.isAbsolute(path),
              (try? protectedLocations.readablePlace(of: URL(filePath: path, directoryHint: .isDirectory))) != nil
        else { throw .outside }
        return try files.folder(at: path)
    }

    private func decoded<Value: Decodable>(
        _ type: Value.Type,
        _ path: String,
        in folder: ClaudeProfileFiles.Folder
    ) -> Value? {
        (try? files.read(path, in: folder)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    // MARK: - enabled

    private struct Enablement: Decodable {
        let overrides: [String]
    }

    /// The rules of each extension; `nil` when the file is there and cannot be read.
    private func rules(in root: ClaudeProfileFiles.Folder) -> [String: [String]]? {
        do {
            let data = try files.read(Self.enablement, in: root)
            return try JSONDecoder().decode([String: Enablement].self, from: data).mapValues(\.overrides)
        } catch ClaudeProfileFiles.Refusal.missing {
            return [:]
        } catch {
            return nil
        }
    }

    /// The user's answer is the one for the home folder: the last rule that matches it wins, and no
    /// rule means on. Rules for projects below it do not change that. A rule is a folder with a
    /// trailing `/`, plus `*` for its subfolders, with `!` for off. `nil` for a pattern of another
    /// form, whose match Wega cannot tell.
    private func isEnabled(by rules: [String]) -> Bool? {
        let folder = home.path(percentEncoded: false)
        let asked = folder.hasSuffix("/") ? folder : folder + "/"
        var isEnabled = true
        for rule in rules {
            let isOff = rule.hasPrefix("!")
            var pattern = rule.dropFirst(isOff ? 1 : 0)
            let coversBelow = pattern.hasSuffix("*")
            if coversBelow { pattern = pattern.dropLast() }
            guard !pattern.contains("*") else { return nil }
            if coversBelow ? asked.hasPrefix(pattern) : asked == pattern { isEnabled = !isOff }
        }
        return isEnabled
    }

    // MARK: - contents

    private struct Hooks: Decodable {
        struct Group: Decodable {
            struct Hook: Decodable {
                init(from decoder: any Decoder) throws {}
            }

            let hooks: [Hook]
        }

        let hooks: [String: [Group]]
    }

    private func contents(of folder: ClaudeProfileFiles.Folder, manifest: Manifest) -> GeminiExtensionContents {
        GeminiExtensionContents(
            mcpServers: manifest.mcpServers.map { $0.value?.count } ?? 0,
            commands: orNone { () throws(ClaudeProfileFiles.Refusal) in
                try commandCount(in: files.folder("commands", in: folder), depth: 0)
            },
            contextFiles: contextFileCount(in: folder, named: manifest.contextFileName),
            hooks: orNone { () throws(ClaudeProfileFiles.Refusal) in
                let data = try files.read("hooks/hooks.json", in: folder)
                guard let file = try? JSONDecoder().decode(Hooks.self, from: data) else { throw .unreadable }
                return file.hooks.values.joined().reduce(0) { $0 + $1.hooks.count }
            },
            skills: orNone { () throws(ClaudeProfileFiles.Refusal) in
                try skillCount(in: files.folder("skills", in: folder))
            }
        )
    }

    /// Zero for a part that is not there, `nil` for one that cannot be read.
    private func orNone(_ count: () throws(ClaudeProfileFiles.Refusal) -> Int) -> Int? {
        do throws(ClaudeProfileFiles.Refusal) {
            return try count()
        } catch {
            return error == .missing ? 0 : nil
        }
    }

    private func contextFileCount(
        in folder: ClaudeProfileFiles.Folder,
        named: ClaudeTolerant<Manifest.ContextNames>?
    ) -> Int? {
        let names: [String]
        if let named {
            guard case .names(let stated) = named.value else { return nil }
            names = stated
        } else {
            names = ["GEMINI.md"]
        }
        guard names.count <= Self.contextNameLimit else { return nil }
        let disk = GuardedCleanupFileSystem(base: LiveCleanupFileSystem(), guard: protectedLocations)
        var found: Set<String> = []
        for name in Set(names) {
            do {
                let place = try disk.realpath(URL(filePath: folder.path + "/" + name, directoryHint: .notDirectory))
                // Gemini CLI leaves out a name that leads out of the extension.
                guard place.path.hasPrefix(folder.path + "/"), try disk.entry(at: place)?.kind == .file else { continue }
                found.insert(place.path)
            } catch CleanupFileSystemError.notFound {
                continue
            } catch {
                return nil
            }
        }
        return found.count
    }

    /// Every `.toml` file below `commands`, as Gemini CLI searches it.
    private func commandCount(
        in folder: ClaudeProfileFiles.Folder,
        depth: Int
    ) throws(ClaudeProfileFiles.Refusal) -> Int {
        // A link to a folder above would never end.
        guard depth < Self.depthLimit else { throw .unreadable }
        var count = 0
        for name in try files.names(in: folder) {
            do throws(ClaudeProfileFiles.Refusal) {
                count += try commandCount(in: files.folder(name, in: folder), depth: depth + 1)
            } catch {
                let isCommand = name.hasSuffix(".toml")
                guard error == .missing || (error == .outside && isCommand) else { throw error }
                if isCommand { count += 1 }
            }
        }
        return count
    }

    /// `SKILL.md` in `skills` itself or in a folder directly in it.
    private func skillCount(in folder: ClaudeProfileFiles.Folder) throws(ClaudeProfileFiles.Refusal) -> Int {
        let names = try files.names(in: folder)
        var count = names.contains("SKILL.md") ? 1 : 0
        for name in names where !name.hasPrefix(".") && name != "node_modules" {
            do throws(ClaudeProfileFiles.Refusal) {
                if try files.names(in: files.folder(name, in: folder)).contains("SKILL.md") { count += 1 }
            } catch {
                guard error == .missing else { throw error }
            }
        }
        return count
    }
}
