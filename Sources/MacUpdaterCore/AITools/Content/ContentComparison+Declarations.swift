import Foundation

extension ContentComparison {
    /// What a plugin declares in its manifest and its configuration files, compared by meaning: a
    /// reformatted file is no change. The values can hold secrets and are never returned.
    struct Declarations {
        private typealias Values = [String: [NSObject]]

        /// An entry declared the same on both sides, with the text it holds.
        private struct Unchanged {
            let part: AIToolsContentChange.Part
            let name: String
            let texts: [String]
        }

        /// The kinds that have a file of their own and may be named by the manifest too.
        private enum Kind: CaseIterable {
            case hooks, servers, languageServers, monitors, settings

            var part: AIToolsContentChange.Part {
                switch self {
                case .hooks, .monitors: .hook
                case .servers: .mcpServer
                case .languageServers: .tool
                case .settings: .access
                }
            }

            var defaultFile: String {
                switch self {
                case .hooks: "hooks/hooks.json"
                case .servers: ".mcp.json"
                case .languageServers: ".lsp.json"
                case .monitors: "monitors/monitors.json"
                case .settings: "settings.json"
                }
            }

            func declaration(in manifest: [String: Any]) -> Any? {
                switch self {
                case .hooks: manifest["hooks"]
                case .servers: manifest["mcpServers"]
                case .languageServers: manifest["lspServers"]
                case .monitors: (manifest["experimental"] as? [String: Any])?["monitors"] ?? manifest["monitors"]
                case .settings: nil
                }
            }

            /// The named entries of one object; `nil` when it does not have the shape of this kind.
            /// `isFile` for the content of a file, which wraps its entries differently than the
            /// manifest does.
            func entries(of value: Any, isFile: Bool) -> [(String, Any)]? {
                if self == .monitors {
                    return (value as? [Any])?.enumerated().map { index, monitor in
                        ((monitor as? [String: Any])?["name"] as? String ?? "monitor \(index + 1)", monitor)
                    }
                }
                guard let object = value as? [String: Any] else { return nil }
                let wrapper: String? = switch self {
                case .hooks: "hooks"
                case .servers: "mcpServers"
                case .languageServers: "lspServers"
                case .monitors, .settings: nil
                }
                if let wrapper, let wrapped = object[wrapper] {
                    return (wrapped as? [String: Any])?.map { ($0.key, $0.value) }
                }
                if self == .hooks, isFile { return nil }
                return object.map { ($0.key, $0.value) }
            }
        }

        private struct Side {
            let folder: ClaudeProfileFiles.Folder
            let files: ClaudeProfileFiles
            /// `nil` when the plugin has a manifest that cannot be understood.
            let manifest: [String: Any]?
            var sources: Set<String> = []

            init(folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles) {
                self.folder = folder
                self.files = files
                manifest = files.manifest(ofPluginAt: ".", in: folder)
            }

            /// `nil` when any place that declares this kind cannot be understood.
            mutating func values(of kind: Kind) -> Values? {
                guard let manifest else { return nil }
                var values: Values = [:]
                var paths: [String] = []
                var inline: [Any] = []
                if let declared = kind.declaration(in: manifest) {
                    let isList = kind == .monitors && (declared as? [Any])?.first is [String: Any]
                    for item in isList ? [declared] : declared as? [Any] ?? [declared] {
                        if let path = item as? String { paths.append(Self.relative(path)) } else { inline.append(item) }
                    }
                }
                sources.insert(kind.defaultFile)
                sources.formUnion(paths)
                var objects = inline.map { ($0, false) }
                for path in Set(paths + [kind.defaultFile]) {
                    do throws(ClaudeProfileFiles.Refusal) {
                        let data = try files.read(path, in: folder)
                        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
                        objects.append((object, true))
                    } catch {
                        // Only the default file may be absent; a named one is part of the content.
                        guard error == .missing, !paths.contains(path) else { return nil }
                    }
                }
                for (object, isFile) in objects {
                    guard let entries = kind.entries(of: object, isFile: isFile) else { return nil }
                    for (name, value) in entries {
                        // `JSONSerialization` only makes `NSObject` values.
                        guard let value = value as? NSObject else { return nil }
                        values[name, default: []].append(value)
                    }
                }
                return values
            }

            private static func relative(_ path: String) -> String {
                var path = path
                for prefix in ["${CLAUDE_PLUGIN_ROOT}/", "./"] where path.hasPrefix(prefix) {
                    path.removeFirst(prefix.count)
                }
                return path
            }
        }

        /// Manifest keys that describe the plugin and let it do nothing.
        private static let descriptive: Set<String> = [
            "$schema", "author", "category", "description", "displayName", "homepage", "keywords", "license",
            "metadata", "name", "repository", "tags", "version",
        ]
        /// Read above, or as the files they name.
        private static let handled: Set<String> = [
            "agents", "experimental", "hooks", "lspServers", "mcpServers", "monitors", "outputStyles", "skills",
        ]

        /// The files these comparisons stand for, so that they are not listed once more as files.
        private(set) var sources: Set<String> = [".claude-plugin/plugin.json", ".claude-plugin/marketplace.json"]
        private(set) var isComplete = true
        private var found: [AIToolsContentChange] = []
        private var unchanged: [Unchanged] = []

        var unchangedHooks: Set<String> { Set(unchanged.filter { $0.part == .hook }.map(\.name)) }

        static func compare(
            _ installed: ClaudeProfileFiles.Folder,
            new target: ClaudeProfileFiles.Folder,
            files: ClaudeProfileFiles
        ) -> Declarations {
            var result = Declarations()
            var old = Side(folder: installed, files: files)
            var new = Side(folder: target, files: files)
            for kind in Kind.allCases {
                let before = old.values(of: kind)
                let after = new.values(of: kind)
                guard let before, let after else {
                    result.isComplete = false
                    continue
                }
                result.found += ContentComparison.differences(before, after, part: kind.part)
                if kind != .settings {
                    for (name, value) in after where before[name] == value {
                        result.unchanged.append(Unchanged(part: kind.part, name: name, texts: value.flatMap(Self.texts)))
                    }
                }
            }
            result.sources.formUnion(old.sources.union(new.sources))
            if let before = old.manifest, let after = new.manifest { result.compare(manifest: before, with: after) }
            return result
        }

        /// The differences, with every entry counted as changed that names a changed file: the
        /// declaration is the same, what it runs is not.
        func changes(naming changedPaths: Set<String>) -> [AIToolsContentChange] {
            found + unchanged.filter { entry in
                entry.texts.contains { text in
                    changedPaths.contains { path in
                        text.hasPrefix(path) || text.contains("/" + path) || text.contains(" " + path)
                    }
                }
            }.map { AIToolsContentChange(part: $0.part, kind: .changed, name: $0.name) }
        }

        private mutating func compare(manifest old: [String: Any], with new: [String: Any]) {
            func named(_ manifest: [String: Any], _ key: String) -> [String: NSObject] {
                (manifest[key] as? [String: Any])?.compactMapValues { $0 as? NSObject } ?? [:]
            }
            found += ContentComparison.differences(named(old, "commands"), named(new, "commands"), part: .instruction)
            found += ContentComparison.differences(named(old, "userConfig"), named(new, "userConfig"), part: .access)
            for key in Set(old.keys).union(new.keys).subtracting(Self.descriptive).subtracting(Self.handled)
            where old[key] as? NSObject != new[key] as? NSObject {
                switch key {
                case "commands", "userConfig":
                    break
                case "dependencies":
                    // What another plugin would bring is not compared here.
                    let kind: AIToolsContentChange.Kind = old[key] == nil ? .added : new[key] == nil ? .removed : .changed
                    found.append(AIToolsContentChange(part: .access, kind: kind, name: key))
                    isComplete = false
                default:
                    isComplete = false
                }
            }
        }

        private static func texts(in value: Any) -> [String] {
            switch value {
            case let text as String: [text]
            case let list as [Any]: list.flatMap(texts)
            case let object as [String: Any]: object.values.flatMap(texts)
            default: []
            }
        }
    }
}
