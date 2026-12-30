import Foundation

/// What the author says about the releases an update brings, read from the changelog that lies in the
/// new content. Nothing is inferred: a file that does not plainly say it gives ``AIToolsReleaseText/notDescribed``.
enum ContentReleaseText {
    private static let fileStems: Set<String> = ["changelog", "changes"]
    private static let fileExtensions: Set<String> = ["", "markdown", "md", "txt"]
    private static let characterLimit = 20_000

    private struct Heading {
        let level: Int
        let title: String
    }

    private struct Section {
        let version: String
        let level: Int
        var lines: [String]
    }

    static func read(
        in target: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles, installedVersion: String?, candidateVersion: String?
    ) -> AIToolsReleaseText {
        guard let installed = installedVersion.map(withoutTagPrefix), let candidate = candidateVersion.map(withoutTagPrefix),
              isNewer(candidate, than: installed) else { return .notDescribed }
        let data: Data
        do throws(ClaudeProfileFiles.Refusal) {
            let names = try files.names(in: target).filter(isChangelog)
            guard names.count == 1, let name = names.first else { return .notDescribed }
            data = try files.read(name, in: target)
        } catch {
            return .unreadable
        }
        guard let text = String(data: data, encoding: .utf8), !text.utf8.contains(0) else { return .unreadable }
        guard let sections = sections(of: plain(text)), isOrdered(sections.map(\.version)) else { return .notDescribed }
        let brought = sections.filter {
            isNewer($0.version, than: installed) && ($0.version == candidate || isNewer(candidate, than: $0.version))
        }
        guard brought.contains(where: { $0.lines.dropFirst().contains { !isBlank($0) } }) else { return .notDescribed }
        return cut(brought.map { trimmed($0.lines) }.joined(separator: "\n\n"))
    }

    private static func isChangelog(_ name: String) -> Bool {
        let name = name.lowercased() as NSString
        return fileStems.contains(name.deletingPathExtension) && fileExtensions.contains(name.pathExtension)
    }

    /// Without the characters that could steer how the words are shown.
    private static func plain(_ text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
        return String(String.UnicodeScalarView(lines.unicodeScalars.filter { scalar in
            scalar == "\n" || scalar == "\t"
                || (scalar.properties.generalCategory != .control && !scalar.properties.isBidiControl && scalar != "\u{FEFF}")
        }))
    }

    // MARK: - Sections

    /// The part of the file below each heading that names a version, in the order of the file; `nil`
    /// when a code block or a comment never ends, or a heading names a range of versions.
    private static func sections(of text: String) -> [Section]? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var sections: [Section] = []
        var isInside = false
        var fence: String?
        var isComment = false
        for (index, line) in lines.enumerated() {
            let bare = line.drop(while: \.isWhitespace)
            var heading: Heading?
            if let open = fence {
                if bare.hasPrefix(open), bare.allSatisfy({ $0 == open.first || $0.isWhitespace }) { fence = nil }
            } else if isComment {
                isComment = !line.contains("-->")
            } else if let opened = openedFence(bare) {
                fence = opened
            } else if opensComment(line) {
                isComment = true
            } else if isLinkDefinition(line) {
                continue
            } else {
                heading = self.heading(at: index, of: lines)
            }
            if let heading {
                if let version = version(of: heading.title) {
                    guard !namesRange(heading.title) else { return nil }
                    sections.append(Section(version: version, level: heading.level, lines: []))
                    isInside = true
                } else if let level = sections.last?.level, heading.level <= level {
                    isInside = false
                }
            }
            if isInside { sections[sections.count - 1].lines.append(line) }
        }
        return fence == nil && !isComment ? sections : nil
    }

    /// The marks that end the code block this line opens.
    private static func openedFence(_ line: Substring) -> String? {
        guard let mark = line.first, mark == "`" || mark == "~" else { return nil }
        let marks = line.prefix { $0 == mark }
        guard marks.count >= 3, mark == "~" || !line.dropFirst(marks.count).contains("`") else { return nil }
        return String(marks)
    }

    private static func opensComment(_ line: String) -> Bool {
        guard let start = line.range(of: "<!--", options: .backwards) else { return false }
        return !line[start.upperBound...].contains("-->")
    }

    private static func isLinkDefinition(_ line: String) -> Bool {
        line.range(of: #"^ {0,3}\[[^\]]+\]:\s*\S"#, options: .regularExpression) != nil
    }

    /// A `#` heading, or a line of text underlined with `=` or `-`.
    private static func heading(at index: Int, of lines: [String]) -> Heading? {
        let line = lines[index]
        if let marks = line.range(of: #"^ {0,3}#{1,6}(?=\s|$)"#, options: .regularExpression) {
            let title = line[marks.upperBound...].trimmingCharacters(in: .whitespaces)
            return Heading(level: line[marks].filter { $0 == "#" }.count, title: title)
        }
        guard index + 1 < lines.count, index == 0 || isBlank(lines[index - 1]),
              let first = line.first, !first.isWhitespace, !"-*+>|".contains(first) else { return nil }
        let underline = lines[index + 1].trimmingCharacters(in: .whitespaces)
        guard let mark = underline.first, mark == "=" || mark == "-", underline.allSatisfy({ $0 == mark }) else { return nil }
        return Heading(level: mark == "=" ? 1 : 2, title: line)
    }

    // MARK: - Versions

    private static let titleStart = #"^\[?(?:(?:version|release)\s+)?v?"#
    private static let number = #"\d+\.\d+(?:\.\d+)?(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?"#

    /// The version a heading starts with, such as `1.2.0` of `[v1.2.0](…) (2026-01-01)`.
    private static func version(of title: String) -> String? {
        let pattern = titleStart + number + #"(?=$|[\]\s(:,–—])"#
        guard let found = title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return title[found].range(of: number, options: .regularExpression).map { String(title[found][$0]) }
    }

    private static func namesRange(_ title: String) -> Bool {
        let pattern = titleStart + number + #"\]?\s*(?:-|–|—|to\s|\.\.)\s*v?\d{1,3}\.\d+"#
        return title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func withoutTagPrefix(_ version: String) -> String {
        version.first == "v" || version.first == "V" ? String(version.dropFirst()) : version
    }

    /// Newest first or oldest first, with no version twice and none that has no place.
    private static func isOrdered(_ versions: [String]) -> Bool {
        let pairs = zip(versions, versions.dropFirst())
        return pairs.allSatisfy { isNewer($0, than: $1) } || pairs.allSatisfy { isNewer($1, than: $0) }
    }

    /// The same order as the comparison that found the update.
    private static func isNewer(_ version: String, than other: String) -> Bool {
        AIToolsComparator.compare(
            [AIToolsInstalledFacts(version: other, gitCommitSha: nil)],
            with: .offers(.version(version), from: .pluginManifest),
            catalogDate: nil
        ).comparison == .newer
    }

    // MARK: - Text

    private static func isBlank(_ line: String) -> Bool {
        line.allSatisfy(\.isWhitespace)
    }

    private static func trimmed(_ lines: [String]) -> String {
        lines.reversed().drop(while: isBlank).reversed().joined(separator: "\n")
    }

    private static func cut(_ text: String) -> AIToolsReleaseText {
        guard text.count > characterLimit else { return .described(text, isCut: false) }
        let start = text.prefix(characterLimit + 1)
        let kept = start.lastIndex(of: "\n").map { start[..<$0] } ?? text.prefix(characterLimit)
        return .described(String(kept), isCut: true)
    }
}
