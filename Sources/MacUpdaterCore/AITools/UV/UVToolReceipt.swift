import Foundation

/// What uv recorded about a tool that was installed by its bare name: the only form that an upgrade
/// was tried on.
struct UVToolReceipt: Equatable, Sendable {
    /// The folder of the launchers.
    let bin: String
    /// The names of the launchers.
    let commands: Set<String>

    /// Throws `.notSupported` for a pin, a range, another source, further packages, saved options and
    /// for every key that is not known.
    init(_ data: Data, of name: UVToolName) throws(AIToolsChangeBlock) {
        guard let document = CodexConfigFile.decode(data) else { throw .unreadable }
        guard document.count == 1, let tool = document["tool"]?.fields,
              Set(tool.keys).isSubset(of: ["requirements", "python", "entrypoints"]),
              tool["requirements"] == .array([.table(["name": .string(name.text)])])
        else { throw .notSupported }

        var folders: Set<String> = []
        var commands: Set<String> = []
        for entry in tool["entrypoints"]?.items ?? [] {
            guard let fields = entry.fields, let command = fields["name"]?.text, let path = fields["install-path"]?.text,
                  let folder = Self.folder(of: path, command: command) else { throw .unreadable }
            guard Set(fields.keys).isSubset(of: ["name", "install-path", "from"]),
                  fields["from"] == nil || fields["from"] == .string(name.text) else { throw .notSupported }
            folders.insert(folder)
            commands.insert(command)
        }
        guard let bin = folders.first else { throw .unreadable }
        guard folders.count == 1 else { throw .notSupported }
        self.bin = bin
        self.commands = commands
    }

    private static func folder(of path: String, command: String) -> String? {
        let components = CleanupPathText.components(of: path)
        guard CleanupPathText.isAbsolute(path), !CleanupPathText.containsNUL(path), components.count > 1,
              components.last == command, !components.contains("."), !components.contains("..") else { return nil }
        return "/" + components.dropLast().joined(separator: "/")
    }
}
