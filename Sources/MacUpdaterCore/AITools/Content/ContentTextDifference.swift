import Foundation

/// How the text of each added, changed or removed file differs between the installed folder and the
/// target folder. Both are only read. Every limit holds for content anyone could have written.
enum ContentTextDifference {
    struct Limits: Sendable {
        /// Names listed in one folder tree, files and folders together.
        var entries = 10_000
        /// Bytes read from one side.
        var readBytes = 256 * 1024 * 1024
        /// A changed file larger than this, in bytes or lines, is not compared.
        var fileBytes = 256 * 1024
        var fileLines = 20_000
        /// Lines shown of one file, and bytes of one line.
        var shownLines = 400
        var lineBytes = 1_000
        /// Bytes compared to find where the long lines of one file differ.
        var lineSteps = 4_000_000
        /// Changed files listed, and bytes of text shown of all of them together.
        var files = 100
        var outputBytes = 512 * 1024
        /// Unchanged lines shown around a change.
        var context = 3
        /// The most edits searched for in one file, and the search steps shared by all files.
        var edits = 1_000
        var steps = 20_000_000

        static let standard = Limits()
    }

    /// A cancelled run stops early and says that it is not complete.
    static func files(
        from installed: ClaudeProfileFiles.Folder,
        to target: ClaudeProfileFiles.Folder,
        files: ClaudeProfileFiles,
        limits: Limits = .standard
    ) -> (files: [AIToolsFileText], isComplete: Bool) {
        // As in `ContentComparison`, a folder with no file is not taken for a removal of everything.
        guard let old = ContentComparison.Tree(root: installed, files: files, limit: limits.entries),
              let new = ContentComparison.Tree(root: target, files: files, limit: limits.entries),
              !old.files.isEmpty, !new.files.isEmpty else { return ([], false) }

        let withheld = Withheld(
            declared: ContentComparison.Declarations.compare(installed, new: target, files: files).sources,
            trees: [old, new]
        )
        var found: [AIToolsFileText] = []
        var isComplete = old.isComplete && new.isComplete
        var budget = Budget(output: limits.outputBytes, steps: limits.steps)
        var oldBytes = 0
        var newBytes = 0
        for path in old.files.union(new.files).sorted() {
            guard !Task.isCancelled else { return (found, false) }
            let before: Side
            let after: Side
            do throws(ClaudeProfileFiles.Refusal) {
                before = try side(path, of: old, files: files)
                after = try side(path, of: new, files: files)
            } catch {
                isComplete = false
                continue
            }
            oldBytes += before.data?.count ?? 0
            newBytes += after.data?.count ?? 0
            guard oldBytes <= limits.readBytes, newBytes <= limits.readBytes else { return (found, false) }

            let kind: AIToolsContentChange.Kind
            switch (before, after) {
            case (.absent, .absent): continue
            case (.absent, _): kind = .added
            case (_, .absent): kind = .removed
            case (.oversized, .oversized):
                // Neither can be read, so nothing tells whether they differ.
                isComplete = false
                continue
            default:
                guard before.data != after.data else { continue }
                kind = .changed
            }
            guard found.count < limits.files else { return (found, false) }
            let (content, mayShowKeptLines) = withheld.contains(path)
                ? (.withheld, false) : content(before, after, limits: limits, budget: &budget)
            found.append(AIToolsFileText(name: path, kind: kind, content: content, mayShowKeptLines: mayShowKeptLines))
        }
        return (found, isComplete && !Task.isCancelled)
    }

    /// What is left for the files still to come.
    struct Budget {
        var output: Int
        var steps: Int
    }

    enum Side {
        case absent
        /// Larger than ``ClaudeProfileFiles`` reads at all.
        case oversized
        case bytes(Data)

        var data: Data? {
            guard case .bytes(let data) = self else { return nil }
            return data
        }
    }

    /// A walk cut short does not list every file, so what it does not list is still looked for.
    private static func side(
        _ path: String,
        of tree: ContentComparison.Tree,
        files: ClaudeProfileFiles
    ) throws(ClaudeProfileFiles.Refusal) -> Side {
        let isListed = tree.files.contains(path)
        guard isListed || !tree.isComplete else { return .absent }
        do throws(ClaudeProfileFiles.Refusal) {
            return .bytes(try files.read(path, in: tree.root))
        } catch {
            if error == .tooLarge { return .oversized }
            if error == .missing, !isListed { return .absent }
            throw error
        }
    }
}
