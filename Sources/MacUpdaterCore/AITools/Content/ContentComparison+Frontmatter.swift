import Foundation

extension ContentComparison {
    /// The header of a Markdown file, read only as far as what it lets the plugin do: the tools it
    /// allows and the hooks it declares. Not a YAML parser.
    enum Frontmatter {
        struct Summary {
            /// Each allowance with the files that grant it.
            private(set) var grants: [String: Set<String>] = [:]
            /// The `hooks` block of each file that has one, as written.
            private(set) var hooks: [String: String] = [:]

            /// `false` when the header is opened and never closed.
            mutating func add(_ data: Data?, at path: String) -> Bool {
                guard let data else { return true }
                guard let blocks = Frontmatter.blocks(of: String(decoding: data, as: UTF8.self)) else { return false }
                var allowances = ["allowed-tools", "tools"].flatMap { Frontmatter.items(of: blocks[$0]) }
                // An agent that names no tools may use every one.
                if path.hasPrefix("agents/"), blocks["tools"] == nil { allowances.append("*") }
                for allowance in allowances {
                    grants[allowance, default: []].insert(path)
                }
                hooks[path] = blocks["hooks"]?.joined(separator: "\n")
                return true
            }
        }

        /// The lines of each top-level key, the one with the key first; `nil` for an unclosed header.
        private static func blocks(of text: String) -> [String: [String]]? {
            var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
            guard lines.first == "---" else { return [:] }
            lines.removeFirst()
            guard let end = lines.firstIndex(of: "---") else { return nil }
            var blocks: [String: [String]] = [:]
            var key: String?
            for line in lines[..<end] {
                if let first = line.first, !first.isWhitespace, first != "-", first != "#",
                   let colon = line.firstIndex(of: ":") {
                    key = String(line[..<colon])
                }
                if let key { blocks[key, default: []].append(line) }
            }
            return blocks
        }

        /// The values of a key written inline, as a list in brackets or as a list of dashes.
        private static func items(of block: [String]?) -> [String] {
            guard let first = block?.first, let colon = first.firstIndex(of: ":") else { return [] }
            var inline = first[first.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if inline.hasPrefix("["), inline.hasSuffix("]") { inline = String(inline.dropFirst().dropLast()) }
            let listed = (block ?? []).dropFirst().compactMap { line -> String? in
                let line = line.trimmingCharacters(in: .whitespaces)
                return line.hasPrefix("-") ? String(line.dropFirst()) : nil
            }
            return (split(inline) + listed)
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'")) }
                .filter { !$0.isEmpty }
        }

        /// At commas and spaces outside parentheses: `Bash(git log:*)` is one allowance.
        private static func split(_ text: String) -> [String] {
            var items: [String] = [""]
            var depth = 0
            for character in text {
                if character == "(" { depth += 1 }
                if character == ")" { depth -= 1 }
                if depth <= 0, character == "," || character == " " {
                    items.append("")
                } else {
                    items[items.count - 1].append(character)
                }
            }
            return items
        }
    }
}
