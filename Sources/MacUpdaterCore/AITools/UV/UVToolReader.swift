import CryptoKit
import Foundation

/// One tool as it is installed, with its record, its packages and its launchers in agreement.
struct UVToolInstall: Equatable, Sendable {
    let version: UVToolVersion
    let interpreter: UVToolInterpreter
    let receipt: UVToolReceipt
    let receiptHash: String
    /// The name and the version of every package in the tool's own environment.
    let packages: [String]
    let absentConditionalNeeds: Set<String>
}

/// What must stay as it is while one tool is changed.
struct UVToolSurroundings: Equatable, Sendable {
    /// A line for each other tool: its name, its packages with their versions and the hash of its receipt.
    let otherTools: [String]
    /// What the folder of the launchers holds beside this tool's own. uv replaces such a file without a word.
    let otherCommands: Set<String>
}

/// Reads the tools that `uv tool` installed at its usual place. It runs and changes nothing.
struct UVToolReader: Sendable {
    private static let receiptName = "uv-receipt.toml"

    let tools: URL
    private let configurations: [URL]
    private let architecture: @Sendable (URL) -> MacVendorArchitecture?
    private let macOS: Int
    private let disk = LiveCleanupFileSystem()

    /// `system` is the folder that the paths of the system's settings start from, `environment` Wega's own.
    init(
        home: URL, system: URL, environment: [String: String],
        architecture: @escaping @Sendable (URL) -> MacVendorArchitecture?, macOS: Int
    ) {
        tools = home.appending(path: ".local/share/uv/tools", directoryHint: .isDirectory)
        let named = ([environment["XDG_CONFIG_HOME"]] + (environment["XDG_CONFIG_DIRS"] ?? "").components(separatedBy: ":"))
            .compactMap { $0 }.filter(CleanupPathText.isAbsolute).map { URL(filePath: $0, directoryHint: .isDirectory) }
        let folders = [home.appending(path: ".config"), system.appending(path: "etc"), system.appending(path: "etc/xdg")]
        configurations = (folders + named).map { $0.appending(path: "uv/uv.toml", directoryHint: .notDirectory) }
        self.architecture = architecture
        self.macOS = macOS
    }

    /// Whether uv has settings of the user's or the system's. An upgrade leaves them out, so it could
    /// take a tool from another place than the user chose. A file Wega may not look at counts.
    var hasConfiguration: Bool {
        configurations.contains { file in
            do { return try disk.entry(at: file) != nil } catch { return true }
        }
    }

    func install(of name: UVToolName) throws(AIToolsChangeBlock) -> UVToolInstall {
        do {
            return try read(name)
        } catch let block as AIToolsChangeBlock {
            throw block
        } catch {
            throw .unreadable
        }
    }

    func surroundings(of name: UVToolName, _ install: UVToolInstall) throws(AIToolsChangeBlock) -> UVToolSurroundings {
        do {
            let files = ClaudeProfileFiles(root: tools)
            let others = try files.names(in: files.folder(at: tools.path)).sorted().filter { $0 != name.text && !$0.hasPrefix(".") }
            let bin = ClaudeProfileFiles(root: URL(filePath: install.receipt.bin, directoryHint: .isDirectory))
            let commands = try bin.names(in: bin.folder(at: install.receipt.bin)).filter { !$0.hasPrefix(".") }
            return UVToolSurroundings(
                otherTools: others.compactMap { line(for: $0, files) },
                otherCommands: Set(commands).subtracting(install.receipt.commands)
            )
        } catch {
            throw .unreadable
        }
    }

    // MARK: - Private

    private func read(_ name: UVToolName) throws -> UVToolInstall {
        let files = ClaudeProfileFiles(root: tools)
        let folder: ClaudeProfileFiles.Folder
        do {
            folder = try files.folder(at: tools.path + "/" + name.text)
        } catch ClaudeProfileFiles.Refusal.missing {
            throw AIToolsChangeBlock.itemMissing
        }
        guard folder.path == (try files.folder(at: tools.path).path) + "/" + name.text else { throw AIToolsChangeBlock.notSupported }

        let data = try files.read(Self.receiptName, in: folder)
        let receipt = try UVToolReceipt(data, of: name)
        let interpreter = try interpreter(of: folder, files)
        let place = try packages(of: folder, files)
        guard place.path.hasSuffix("/python" + interpreter.version.release.prefix(2).map(String.init).joined(separator: ".") + "/site-packages")
        else { throw AIToolsChangeBlock.notSupported }
        let packages = try UVToolPackages(in: place, of: folder, files)
        guard let own = packages.all.first(where: { $0.name == name }) else { throw AIToolsChangeBlock.unreadable }
        guard let version = own.version, !own.hasOtherSource else { throw AIToolsChangeBlock.notSupported }
        try requireLaunchers(receipt, of: folder)
        return UVToolInstall(
            version: version, interpreter: interpreter, receipt: receipt, receiptHash: Self.hash(data),
            packages: packages.all.map(\.label).sorted(), absentConditionalNeeds: packages.absentConditionalNeeds
        )
    }

    private func interpreter(of folder: ClaudeProfileFiles.Folder, _ files: ClaudeProfileFiles) throws -> UVToolInterpreter {
        let settings = String(decoding: try files.read("pyvenv.cfg", in: folder), as: UTF8.self)
        func value(_ key: String) -> String? {
            settings.split(whereSeparator: \.isNewline).lazy
                .map { $0.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) } }
                .first { $0.count == 2 && $0[0] == key }?[1]
        }
        let python = try disk.realpath(URL(filePath: folder.path + "/bin/python", directoryHint: .notDirectory))
        guard try isProgram(python) else { throw AIToolsChangeBlock.unreadable }
        guard value("implementation") == "CPython", let version = value("version_info").flatMap({ UVToolVersion($0) })
        else { throw AIToolsChangeBlock.notSupported }
        return UVToolInterpreter(version: version, architecture: architecture(python), macOS: macOS)
    }

    private func packages(of folder: ClaudeProfileFiles.Folder, _ files: ClaudeProfileFiles) throws -> ClaudeProfileFiles.Folder {
        let pythons = try files.names(in: files.folder("lib", in: folder)).filter { $0.hasPrefix("python") }
        guard pythons.count == 1 else { throw AIToolsChangeBlock.unreadable }
        return try files.folder("lib/\(pythons[0])/site-packages", in: folder)
    }

    private func requireLaunchers(_ receipt: UVToolReceipt, of folder: ClaudeProfileFiles.Folder) throws {
        for command in receipt.commands {
            let launcher = URL(filePath: receipt.bin + "/" + command, directoryHint: .notDirectory)
            guard let entry = try disk.entry(at: launcher) else { throw AIToolsChangeBlock.unreadable }
            guard entry.kind == .symlink else { throw AIToolsChangeBlock.notSupported }
            let program = try disk.realpath(launcher)
            guard program.path == folder.path + "/bin/" + command else { throw AIToolsChangeBlock.notSupported }
            guard try isProgram(program) else { throw AIToolsChangeBlock.unreadable }
        }
    }

    private func isProgram(_ place: URL) throws -> Bool {
        guard let entry = try disk.entry(at: place) else { return false }
        return entry.kind == .file && entry.isExecutable
    }

    /// `nil` for what is not a folder. A tool that cannot be read is still told apart by its name.
    private func line(for tool: String, _ files: ClaudeProfileFiles) -> String? {
        guard let folder = try? files.folder(at: tools.path + "/" + tool) else { return nil }
        let records = try? UVToolPackages.records(in: packages(of: folder, files), files)
        let receipt = try? files.read(Self.receiptName, in: folder)
        return ([tool, receipt.map(Self.hash) ?? "?"] + (records ?? ["?"])).joined(separator: "\t")
    }

    private static func hash(_ data: Data) -> String {
        AIToolsSkillLocalChanges.hex(SHA256.hash(data: data))
    }
}
