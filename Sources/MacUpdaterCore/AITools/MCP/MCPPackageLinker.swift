import Foundation

/// Links a permanently installed server to the package its program comes from. A link needs the
/// program's real path to lie in the package's folder and the package's own files to name it. Files
/// and links are read; nothing is run or changed.
public struct MCPPackageLinker: Sendable {
    private let fileSystem: any CleanupFileSystem
    private let classifier: CleanupSourceClassifier
    private let uvTools: [String]
    private let npmPrefix: [String]?
    private let searchPath: [String]?

    /// `npmPrefix` is the global prefix of the npm that Wega updates with, `searchPath` the login
    /// shell's `PATH`; each is `nil` when it is not known, and then confirms nothing.
    public init(
        home: URL,
        brewPrefix: URL?,
        npmPrefix: URL?,
        searchPath: [String]?,
        fileSystem: (any CleanupFileSystem)? = nil
    ) {
        let disk = fileSystem ?? GuardedCleanupFileSystem(
            base: LiveCleanupFileSystem(),
            guard: ProtectedLocationGuard(home: home, mounts: LiveMountTable())
        )
        // Programs are judged by their real paths, so the places they are judged against are too.
        let real = { (url: URL) in (try? disk.realpath(url)) ?? url }
        self.fileSystem = disk
        classifier = CleanupSourceClassifier(home: real(home), brewPrefix: brewPrefix.map(real))
        uvTools = CleanupPathText.components(of: real(home).path) + [".local", "share", "uv", "tools"]
        self.npmPrefix = npmPrefix.map { CleanupPathText.components(of: real($0).path) }
        self.searchPath = searchPath
    }

    /// `nil` for a server that is not a permanently installed program: its kind says why Wega does
    /// not update it.
    public func link(for server: AIToolsMCPServer) -> AIToolsMCPPackageLink? {
        guard AIToolsMCPServerKind(server).install == .localProgram else { return nil }
        do {
            let program: Program?
            switch server.programPlace?.kind {
            case nil, .notEstablished: return .none(.placeNotEstablished)
            case .path(let path): program = try self.program(at: URL(filePath: path, directoryHint: .notDirectory))
            case .searched(let name):
                guard let searchPath else { return .none(.placeNotEstablished) }
                program = try searchPath.lazy.filter(CleanupPathText.isAbsolute).compactMap {
                    try self.program(at: URL(filePath: $0, directoryHint: .isDirectory)
                        .appending(path: name, directoryHint: .notDirectory))
                }.first
            }
            return program.map(link) ?? .none(.programMissing)
        } catch {
            return .none(.placeNotEstablished)
        }
    }

    // MARK: - program

    private struct Program {
        let place: URL
        let real: URL
        let components: [String]
    }

    /// `nil` when nothing at `place` could be run. It throws when Wega may not look there.
    private func program(at place: URL) throws -> Program? {
        do {
            let real = try fileSystem.realpath(place)
            guard let entry = try fileSystem.entry(at: real), entry.kind == .file, entry.isExecutable else { return nil }
            return Program(place: place, real: real, components: CleanupPathText.components(of: real.path))
        } catch CleanupFileSystemError.notFound, CleanupFileSystemError.symlinkLoop {
            return nil
        }
    }

    private func link(_ program: Program) -> AIToolsMCPPackageLink {
        // A shim runs whichever version its manager selects, so its real path says nothing.
        let directory = program.place.deletingLastPathComponent()
        let shim = (try? fileSystem.realpath(directory))?.appending(path: program.place.lastPathComponent) ?? program.place
        if classifier.shimManager(ofCopyAt: shim) != nil { return .none(.versionManager) }

        let source = classifier.classify(program.real)
        switch source {
        case .homebrewFormula(let name):
            return confirmed(formula(name, version: version(of: program, from: source), in: program.components))
        case .homebrewCask(let token):
            return confirmed(cask(token, version: version(of: program, from: source), in: program.components))
        case .packageManager(.npm):
            return npmLink(program)
        case .versionManager(.uv) where CleanupSourceClassifier.isUnder(program.components, uvTools):
            return confirmed(uvTool(program))
        case .versionManager:
            return .none(.versionManager)
        case .appManaged, .appBundle:
            return .none(.partOfAnApp)
        case .system, .standalone, .packageManager, .nativeVersionDirectory:
            return .none(.unknownInstaller)
        }
    }

    private func confirmed(_ package: AIToolsMCPPackage?) -> AIToolsMCPPackageLink {
        package.map(AIToolsMCPPackageLink.package) ?? .none(.packageNotConfirmed)
    }

    // MARK: - Homebrew

    private struct FormulaReceipt: Decodable {
        struct Source: Decodable { let tap: String? }
        let source: Source
    }

    private func version(of program: Program, from source: CleanupSource) -> String? {
        CleanupVersionExtractor.version(fromRealpath: program.real, source: source)
    }

    private func formula(_ name: String, version: String?, in components: [String]) -> AIToolsMCPPackage? {
        guard let version, let keg = folder(ending: ["Cellar", name, version], in: components),
              contents(".brew/\(name).rb", of: keg) != nil,
              let receipt = decoded(FormulaReceipt.self, "INSTALL_RECEIPT.json", of: keg),
              let tap = receipt.source.tap, !tap.isEmpty else { return nil }
        return .homebrewFormula(name, tap: tap == "homebrew/core" ? nil : tap)
    }

    /// Homebrew keeps the definition a cask was installed from under its version and the time.
    private func cask(_ token: String, version: String?, in components: [String]) -> AIToolsMCPPackage? {
        guard let version, let versionFolder = folder(ending: ["Caskroom", token, version], in: components) else { return nil }
        let records = Self.url(versionFolder.dropLast()).appending(path: ".metadata/\(version)", directoryHint: .isDirectory)
        let isRecorded = ((try? fileSystem.contents(of: records)) ?? []).contains { record in
            ["json", "rb"].contains { ending in
                let definition = record.url.appending(path: "Casks/\(token).\(ending)", directoryHint: .notDirectory)
                return (try? fileSystem.entry(at: definition))?.kind == .file
            }
        }
        return isRecorded ? .homebrewCask(token) : nil
    }

    // MARK: - npm

    private struct PackageManifest: Decodable {
        let name: String
        let bin: Commands?

        enum Commands: Decodable {
            case single(String)
            case named([String: String])

            init(from decoder: any Decoder) throws {
                if let path = try? String(from: decoder) {
                    self = .single(path)
                } else {
                    self = .named(try [String: String](from: decoder))
                }
            }
        }

        /// A single command is named after the package, without its scope.
        func path(of command: String) -> String? {
            switch bin {
            case .single(let path): CleanupPathText.components(of: name).last == command ? path : nil
            case .named(let paths): paths[command]
            case nil: nil
            }
        }
    }

    private func npmLink(_ program: Program) -> AIToolsMCPPackageLink {
        let components = program.components
        guard let modules = components.firstIndex(of: "node_modules"), modules > 0, components[modules - 1] == "lib" else {
            return .none(.packageNotConfirmed)
        }
        let inside = components[(modules + 1)...]
        let package = inside.prefix(inside.first?.hasPrefix("@") == true ? 2 : 1)
        let folder = components[..<package.endIndex]
        guard let manifest = decoded(PackageManifest.self, "package.json", of: folder),
              manifest.name == package.joined(separator: "/"),
              let path = manifest.path(of: program.place.lastPathComponent),
              let command = try? fileSystem.realpath(Self.url(folder).appending(path: path, directoryHint: .notDirectory)),
              CleanupPathText.components(of: command.path) == components
        else { return .none(.packageNotConfirmed) }
        guard Array(components[..<(modules - 1)]) == npmPrefix else { return .none(.anotherNpm) }
        return .package(.npm(manifest.name))
    }

    // MARK: - uv

    /// uv writes `uv-receipt.toml` into a tool's folder: the packages it was asked for and the
    /// commands it put in place, each with the package that brings it.
    private func uvTool(_ program: Program) -> AIToolsMCPPackage? {
        let inside = program.components.dropFirst(uvTools.count)
        guard let name = inside.first, let command = inside.last, inside.count == 3, inside.dropFirst().first == "bin",
              let data = contents("uv-receipt.toml", of: program.components[...inside.startIndex]),
              let tool = CodexConfigFile.decode(data)?["tool"]?.fields,
              tool["requirements"]?.items?.contains(where: { $0.fields?["name"]?.text == name }) == true,
              tool["entrypoints"]?.items?.contains(where: { entry in
                  let fields = entry.fields
                  return fields?["name"]?.text == command && (fields?["from"] == nil || fields?["from"]?.text == name)
              }) == true
        else { return nil }
        return .uvTool(name)
    }

    // MARK: - files

    private func folder(ending names: [String], in components: [String]) -> ArraySlice<String>? {
        guard let start = components.firstIndex(of: names[0]), components.count > start + names.count,
              Array(components[start ..< start + names.count]) == names else { return nil }
        return components[..<(start + names.count)]
    }

    private func decoded<Value: Decodable>(_ type: Value.Type, _ file: String, of folder: ArraySlice<String>) -> Value? {
        contents(file, of: folder).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func contents(_ file: String, of folder: ArraySlice<String>) -> Data? {
        let root = Self.url(folder)
        let files = ClaudeProfileFiles(root: root)
        return try? files.read(file, in: files.folder(at: root.path))
    }

    private static func url(_ folder: ArraySlice<String>) -> URL {
        URL(filePath: "/" + folder.joined(separator: "/"), directoryHint: .isDirectory)
    }
}
