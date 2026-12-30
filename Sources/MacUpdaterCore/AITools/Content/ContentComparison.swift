import Foundation

/// What differs between the installed folder of a plugin and the folder an update would bring. Both
/// are read as plain text within the limits of ``ClaudeProfileFiles``; nothing is run or rendered, and
/// the differences are only returned.
enum ContentComparison {
    struct Limits: Sendable {
        /// Names listed in one folder tree, files and folders together.
        let entries: Int
        /// Bytes read from one side.
        let bytes: Int

        static let standard = Limits(entries: 10_000, bytes: 256 * 1024 * 1024)
    }

    /// A mode change alone is not seen: the files are only read.
    static func changes(
        from installed: ClaudeProfileFiles.Folder,
        to target: ClaudeProfileFiles.Folder,
        files: ClaudeProfileFiles,
        limits: Limits = .standard
    ) -> AIToolsContentChanges {
        guard let old = Tree(root: installed, files: files, limit: limits.entries),
              let new = Tree(root: target, files: files, limit: limits.entries),
              !old.files.isEmpty, !new.files.isEmpty else { return .unverified }
        let declared = Declarations.compare(installed, new: target, files: files)
        var comparison = FileComparison(skipped: declared.sources, unknown: old.unknown.union(new.unknown))
        comparison.compare(old, new, files: files, byteLimit: limits.bytes)

        var changes = comparison.changes
        changes.formUnion(declared.changes(naming: comparison.changedPaths))
        changes.formUnion(comparison.frontmatterChanges)
        // A hook can reach code its declaration does not name, such as a file its script loads.
        if changes.contains(where: { [.script, .tool].contains($0.part) && $0.kind != .removed }) {
            let known = Set(changes.filter { $0.part == .hook }.map(\.name))
            changes.formUnion(declared.unchangedHooks.union(comparison.unchangedHooks).subtracting(known).map {
                AIToolsContentChange(part: .hook, kind: .changed, name: $0)
            })
        }
        return AIToolsContentChanges(
            changes: changes.sorted { $0.precedes($1) },
            isComplete: declared.isComplete && comparison.isComplete && old.isComplete && new.isComplete
        )
    }

    /// The changes between two sets of named values, such as the servers each side declares.
    static func differences<Value: Equatable>(
        _ old: [String: Value],
        _ new: [String: Value],
        part: AIToolsContentChange.Part
    ) -> [AIToolsContentChange] {
        Set(old.keys).union(new.keys).compactMap { name in
            let kind: AIToolsContentChange.Kind
            switch (old[name], new[name]) {
            case (nil, _): kind = .added
            case (_, nil): kind = .removed
            case let (before, after) where before != after: kind = .changed
            default: return nil
            }
            return AIToolsContentChange(part: part, kind: kind, name: name)
        }
    }
}

private extension AIToolsContentChange {
    /// By part, then name, then kind, so that equal content gives equal results.
    func precedes(_ other: AIToolsContentChange) -> Bool {
        if part != other.part {
            return Part.allCases.firstIndex(of: part) ?? 0 < Part.allCases.firstIndex(of: other.part) ?? 0
        }
        if name != other.name { return name < other.name }
        return Kind.allCases.firstIndex(of: kind) ?? 0 < Kind.allCases.firstIndex(of: other.kind) ?? 0
    }
}
