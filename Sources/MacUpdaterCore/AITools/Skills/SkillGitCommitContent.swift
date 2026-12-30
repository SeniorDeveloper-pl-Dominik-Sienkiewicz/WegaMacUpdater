import Foundation

/// The files of one commit, judged without checking them out.
struct SkillGitCommitContent {
    private struct Entry {
        let isFile: Bool
        let object: String
        let path: String
    }

    /// Entries at the top of a repository that make it a plugin, a project or an agent's own folder.
    private static let otherUses: Set<String> = [
        ".claude-plugin", ".codex-plugin", ".cursor-plugin", ".claude", ".agents", ".codex", ".cursor", ".gemini",
        ".mcp.json", "gemini-extension.json", "claude.md", "agents.md", "gemini.md"
    ]
    private static let converting: Set<String> = ["filter", "ident", "working-tree-encoding"]

    private let entries: [Entry]

    /// Throws when Git would run or apply a conversion to a file of the commit.
    static func read(_ commit: String, in repository: String, _ command: SkillGitCommand) async throws -> Self {
        let listing = try await command.answer(["ls-tree", "-r", "-z", commit], in: repository)
        let entries = try listing.split(separator: "\0").map { record in
            let halves = record.split(separator: "\t", maxSplits: 1)
            let fields = halves.first?.split(separator: " ") ?? []
            guard halves.count == 2, fields.count == 3, !halves[1].contains("\u{FFFD}") else {
                throw AIToolsChangeBlock.unreadable
            }
            return Entry(isFile: fields[1] == "blob", object: String(fields[2]), path: String(halves[1]))
        }
        for entry in entries where entry.path.split(separator: "/").last?.lowercased() == ".gitattributes" {
            let attributes = try await command.answer(["cat-file", "blob", entry.object], in: repository)
            guard !converts(attributes) else { throw AIToolsChangeBlock.repositoryHooks }
        }
        return Self(entries: entries)
    }

    var holdsSkill: Bool { entries.contains { $0.isFile && $0.path.lowercased() == "skill.md" } }

    /// The skill at the top must be all there is: no second skill at any depth, no submodule, and
    /// nothing that makes the repository a plugin or a project as well.
    func requireOnlyThisSkill() throws {
        let isDedicated = entries.allSatisfy { entry in
            let path = entry.path.lowercased()
            return entry.isFile && path != ".gitmodules" && !path.hasSuffix("/skill.md")
                && !Self.otherUses.contains(String(path.prefix { $0 != "/" }))
        }
        guard isDedicated else { throw AIToolsChangeBlock.repositoryShared }
    }

    /// Whether a text of Git attributes, macros included, sets one that rewrites files.
    static func converts(_ attributes: String) -> Bool {
        attributes.split(whereSeparator: \.isNewline).contains { line in
            let words = line.split(whereSeparator: \.isWhitespace)
            guard words.first?.hasPrefix("#") != true else { return false }
            return words.dropFirst().contains { word in
                converting.contains(String(word.prefix { $0 != "=" })) || word == "eol=crlf"
            }
        }
    }
}
