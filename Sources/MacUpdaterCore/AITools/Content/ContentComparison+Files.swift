import Foundation

extension ContentComparison {
    /// The files below one folder, as paths relative to it.
    struct Tree {
        private static let depthLimit = 32
        /// What a client or Git writes into its own copy; no part of the plugin's content.
        private static let ownMarks: Set<String> = [".git", ".in_use", ".orphaned_at"]

        let root: ClaudeProfileFiles.Folder
        private(set) var files: Set<String> = []
        /// Paths whose content or listing could not be had.
        private(set) var unknown: Set<String> = []
        private(set) var isComplete = true
        private var remaining: Int

        /// `nil` when the folder itself cannot be listed.
        init?(root: ClaudeProfileFiles.Folder, files access: ClaudeProfileFiles, limit: Int) {
            self.root = root
            remaining = limit
            guard let names = try? access.names(in: root) else { return nil }
            walk(names, under: "", ancestors: [root.path], access: access)
        }

        private mutating func walk(
            _ names: [String],
            under prefix: String,
            ancestors: Set<String>,
            access: ClaudeProfileFiles
        ) {
            for name in names.sorted() where name != ".DS_Store" && !(prefix.isEmpty && Self.ownMarks.contains(name)) {
                guard remaining > 0 else {
                    isComplete = false
                    return
                }
                remaining -= 1
                let path = prefix + name
                do throws(ClaudeProfileFiles.Refusal) {
                    let folder = try access.folder(path, in: root)
                    // A link back to a folder above would be walked for ever.
                    guard !ancestors.contains(folder.path), ancestors.count < Self.depthLimit else {
                        skip(path)
                        continue
                    }
                    walk(try access.names(in: folder), under: path + "/", ancestors: ancestors.union([folder.path]), access: access)
                } catch {
                    // Not a folder: a file, or a link to nothing that reading will refuse.
                    if error == .missing { files.insert(path) } else { skip(path) }
                }
            }
        }

        private mutating func skip(_ path: String) {
            unknown.insert(path)
            isComplete = false
        }
    }

    /// Compares the files one pair at a time, so that only two are held at once.
    struct FileComparison {
        private let skipped: Set<String>
        private let unknown: Set<String>
        private(set) var changes: Set<AIToolsContentChange> = []
        private(set) var changedPaths: Set<String> = []
        private(set) var isComplete = true
        private var oldFrontmatter = Frontmatter.Summary()
        private var newFrontmatter = Frontmatter.Summary()

        init(skipped: Set<String>, unknown: Set<String>) {
            self.skipped = skipped
            self.unknown = unknown
        }

        var frontmatterChanges: [AIToolsContentChange] {
            ContentComparison.differences(oldFrontmatter.grants, newFrontmatter.grants, part: .access)
                + ContentComparison.differences(oldFrontmatter.hooks, newFrontmatter.hooks, part: .hook)
        }

        /// The files whose header declares the same hooks on both sides.
        var unchangedHooks: Set<String> {
            Set(newFrontmatter.hooks.filter { oldFrontmatter.hooks[$0.key] == $0.value }.keys)
        }

        mutating func compare(_ old: Tree, _ new: Tree, files: ClaudeProfileFiles, byteLimit: Int) {
            var oldBytes = 0
            var newBytes = 0
            for path in old.files.union(new.files).sorted() where !isUnknown(path) {
                let before: Data?
                let after: Data?
                do throws(ClaudeProfileFiles.Refusal) {
                    before = old.files.contains(path) ? try files.read(path, in: old.root) : nil
                    after = new.files.contains(path) ? try files.read(path, in: new.root) : nil
                } catch {
                    isComplete = false
                    continue
                }
                oldBytes += before?.count ?? 0
                newBytes += after?.count ?? 0
                guard oldBytes <= byteLimit, newBytes <= byteLimit else {
                    isComplete = false
                    return
                }
                if path.hasSuffix(".md") {
                    isComplete = oldFrontmatter.add(before, at: path) && isComplete
                    isComplete = newFrontmatter.add(after, at: path) && isComplete
                }
                guard before != after else { continue }
                changedPaths.insert(path)
                guard !skipped.contains(path) else { continue }
                let kind: AIToolsContentChange.Kind = before == nil ? .added : after == nil ? .removed : .changed
                let part = Self.part(of: path, contents: [before, after].compactMap(\.self))
                changes.insert(AIToolsContentChange(part: part, kind: kind, name: path))
            }
        }

        /// A path below a folder that one side could not list says nothing about the other side.
        private func isUnknown(_ path: String) -> Bool {
            unknown.contains { path == $0 || path.hasPrefix($0 + "/") }
        }

        private static let scriptExtensions: Set<String> = [
            "applescript", "bash", "bat", "cjs", "cmd", "fish", "js", "jsx", "mjs", "php", "pl", "ps1", "py", "rb",
            "sh", "swift", "ts", "tsx", "zsh",
        ]
        private static let binaryExtensions: Set<String> = ["class", "dylib", "jar", "node", "pyc", "so", "wasm"]
        /// Mach-O of both byte orders, universal binaries and ELF.
        private static let executableMagic: [[UInt8]] = [
            [0xCF, 0xFA, 0xED, 0xFE], [0xCE, 0xFA, 0xED, 0xFE], [0xCA, 0xFE, 0xBA, 0xBE], [0x7F, 0x45, 0x4C, 0x46],
        ]

        private static func part(of path: String, contents: [Data]) -> AIToolsContentChange.Part {
            let suffix = (path as NSString).pathExtension.lowercased()
            if path.hasPrefix("bin/") { return .tool }
            if path.hasPrefix("hooks/"), suffix != "md" { return .hook }
            if binaryExtensions.contains(suffix) || contents.contains(where: { data in
                executableMagic.contains { data.starts(with: $0) }
            }) {
                return .tool
            }
            if scriptExtensions.contains(suffix) || contents.contains(where: { $0.starts(with: Array("#!".utf8)) }) {
                return .script
            }
            return .instruction
        }
    }
}
