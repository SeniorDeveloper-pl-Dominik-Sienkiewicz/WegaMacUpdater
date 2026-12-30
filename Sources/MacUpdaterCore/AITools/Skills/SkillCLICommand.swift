import Foundation

/// An installed Skills CLI and the Node.js that runs it. Nothing is ever downloaded to get one.
struct SkillCLICommand: Equatable, Sendable {
    /// The versions whose update was tried in an isolated home: what it changes, deletes and records.
    /// Add one only after the same trial with it.
    static let checkedVersions: Set<String> = ["1.13.1"]

    let entry: URL
    let node: URL

    private struct Manifest: Decodable {
        let name: String
        let version: String
    }

    /// The first copy in `folders`, which come in the order of `PATH`, that is the npm package itself.
    static func locate(
        in folders: [String], fileSystem: any CleanupFileSystem
    ) throws(AIToolsChangeBlock) -> SkillCLICommand {
        var isUnknownPresent = false
        for folder in folders {
            guard let entry = executable("skills", in: folder, fileSystem) else { continue }
            guard let version = version(ofPackageAt: entry) else {
                isUnknownPresent = true
                continue
            }
            guard checkedVersions.contains(version) else { throw .toolVersionUnchecked }
            guard let node = ([folder] + folders).first(where: { executable("node", in: $0, fileSystem) != nil }) else {
                throw .toolMissing
            }
            return SkillCLICommand(
                entry: entry, node: URL(filePath: node, directoryHint: .isDirectory).appending(path: "node", directoryHint: .notDirectory)
            )
        }
        throw isUnknownPresent ? .toolVersionUnchecked : .toolMissing
    }

    /// Whether what `node --version` printed is a Node.js the checked versions run on.
    static func isNodeSupported(_ answer: String) -> Bool {
        guard let version = answer.prefixMatch(of: /v([0-9]{1,4})\.([0-9]{1,4})\.[0-9]+\s*$/)?.output,
              let major = Int(version.1), let minor = Int(version.2) else { return false }
        return (major, minor) >= (22, 20)
    }

    /// The file a command leads to, with every link followed.
    private static func executable(_ name: String, in folder: String, _ fileSystem: any CleanupFileSystem) -> URL? {
        let path = URL(filePath: folder, directoryHint: .isDirectory).appending(path: name, directoryHint: .notDirectory)
        guard let real = try? fileSystem.realpath(path), let found = try? fileSystem.entry(at: real),
              found.kind == .file, found.isExecutable else { return nil }
        return real
    }

    private static func version(ofPackageAt entry: URL) -> String? {
        guard Array(CleanupPathText.components(of: entry.path).suffix(4)) == ["node_modules", "skills", "bin", "cli.mjs"]
        else { return nil }
        let package = entry.deletingLastPathComponent().deletingLastPathComponent()
        let files = ClaudeProfileFiles(root: package)
        guard let data = try? files.read("package.json", in: files.folder(at: package.path)),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data), manifest.name == "skills"
        else { return nil }
        return manifest.version
    }
}
