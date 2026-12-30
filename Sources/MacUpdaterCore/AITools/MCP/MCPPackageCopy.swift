import Foundation

/// The copy of a package that a server's program lies in, found by the program's real path. Only
/// names, links and the package's own version record are read.
struct MCPPackageCopy {
    private let program: [String]

    /// `nil` when the program's place is not known or nothing there can be run.
    init?(of server: AIToolsMCPServer, searchPath: [String]?, fileSystem: any CleanupFileSystem) {
        let places: [String] = switch server.programPlace?.kind {
        case .path(let path): [path]
        case .searched(let name): (searchPath ?? []).filter(CleanupPathText.isAbsolute).map { "\($0)/\(name)" }
        case .notEstablished, nil: []
        }
        let found = places.lazy.compactMap { place -> [String]? in
            guard let real = try? fileSystem.realpath(URL(filePath: place, directoryHint: .notDirectory)),
                  let entry = try? fileSystem.entry(at: real), entry.kind == .file, entry.isExecutable else { return nil }
            return CleanupPathText.components(of: real.path)
        }.first
        guard let found else { return nil }
        program = found
    }

    /// The package by its place alone, which does not confirm it: `MCPPackageLinker` does.
    var npmPackageName: String? {
        npmFolder.map { $0.drop { $0 != Self.npmModules }.dropFirst().joined(separator: "/") }
    }

    func version(of package: AIToolsMCPPackage) -> String? {
        switch package {
        case .homebrewFormula, .homebrewCask: return versionIndex(in: package).map { program[$0] }
        case .npm:
            guard let npmFolder else { return nil }
            let root = Self.url(npmFolder)
            let files = ClaudeProfileFiles(root: root)
            guard let data = try? files.read("package.json", in: files.folder(at: root.path)) else { return nil }
            return (try? JSONDecoder().decode(Manifest.self, from: data))?.version
        case .uvTool(let name): return uvVersion(of: name)
        }
    }

    /// Whether one of `processes` runs this very program from another version's folder. Only Homebrew
    /// keeps each version in a folder of its own, so for other packages the answer is always no.
    func isRunFromAnotherVersion(of package: AIToolsMCPPackage, in processes: [CleanupProcess]) -> Bool {
        guard let index = versionIndex(in: package) else { return false }
        return processes.contains { process in
            var running = CleanupPathText.components(of: process.executablePath)
            guard running.count == program.count, running[index] != program[index] else { return false }
            running[index] = program[index]
            return running == program
        }
    }

    // MARK: - Private

    private struct Manifest: Decodable { let version: String }

    private static let npmModules = "node_modules"

    private var npmFolder: ArraySlice<String>? {
        guard let modules = program.firstIndex(of: Self.npmModules) else { return nil }
        let inside = program[(modules + 1)...]
        let name = inside.prefix(inside.first?.hasPrefix("@") == true ? 2 : 1)
        return name.isEmpty ? nil : program[..<name.endIndex]
    }

    private func versionIndex(in package: AIToolsMCPPackage) -> Int? {
        let folder: [String]
        switch package {
        case .homebrewFormula(let name, _): folder = ["Cellar", name]
        case .homebrewCask(let token): folder = ["Caskroom", token]
        case .npm, .uvTool: return nil
        }
        guard let start = program.firstIndex(of: folder[0]), program.count > start + 3, program[start + 1] == folder[1]
        else { return nil }
        return start + 2
    }

    /// uv keeps each tool in an environment of its own, where the package's record carries its version
    /// in the folder name: `docs_tool-1.0.0.dist-info`.
    private func uvVersion(of name: String) -> String? {
        let bin = program.count - 2
        guard bin > 0, program[bin] == "bin", program[bin - 1] == name else { return nil }
        let root = Self.url(program[..<bin])
        let files = ClaudeProfileFiles(root: root)
        guard let library = try? files.folder("lib", in: files.folder(at: root.path)),
              let pythons = try? files.names(in: library).filter({ $0.hasPrefix("python") }) else { return nil }
        let versions = pythons.flatMap { python -> [String] in
            guard let packages = try? files.folder("\(python)/site-packages", in: library),
                  let names = try? files.names(in: packages) else { return [] }
            return names.compactMap { Self.recordedVersion(in: $0, of: name) }
        }
        return versions.count == 1 ? versions[0] : nil
    }

    private static func recordedVersion(in folder: String, of name: String) -> String? {
        guard let match = folder.wholeMatch(of: /(.+)-([^-]+)\.dist-info/), normalized(match.1) == normalized(name) else { return nil }
        return String(match.2)
    }

    /// Python package names are equal whatever their case and separators.
    private static func normalized(_ name: some StringProtocol) -> String {
        String(name).lowercased().replacing(/[-_.]+/, with: "-")
    }

    private static func url(_ folder: ArraySlice<String>) -> URL {
        URL(filePath: "/" + folder.joined(separator: "/"), directoryHint: .isDirectory)
    }
}
