import Foundation

/// What the author says about the releases an update brings, read from the changelog that lies in the
/// new content. Nothing is inferred: a file that does not plainly say it gives ``AIToolsReleaseText/notDescribed``,
/// and text that may belong to these releases but is not shown is named as a gap.
enum ContentReleaseText {
    private static let fileStems: Set<String> = ["changelog", "changes"]
    private static let fileExtensions: Set<String> = ["", "markdown", "md", "txt"]
    private static let characterLimit = 20_000
    private static let fileSizeLimit = 256 * 1024

    /// The lines from one heading to the next that starts another part.
    private struct Section {
        enum Owner {
            case release(String)
            /// A version that may be a release or a topic, or no version at all.
            case unclear(String?)
            case unreleased
        }

        let owner: Owner
        var lines: [String]

        var hasText: Bool {
            lines.dropFirst().contains { line in
                !isBlank(line) && !line.allSatisfy { $0 == "=" || $0 == "-" || $0.isWhitespace }
            }
        }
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
        guard data.count <= fileSizeLimit, let text = String(data: data, encoding: .utf8), !text.utf8.contains(0) else { return .unreadable }
        guard let sections = sections(of: plain(text)) else { return .notDescribed }
        return described(sections, after: installed, upTo: candidate)
    }

    private static func described(_ sections: [Section], after installed: String, upTo candidate: String) -> AIToolsReleaseText {
        func isBrought(_ version: String) -> Bool {
            isNewer(version, than: installed) && [.newer, .equal].contains(comparison(of: candidate, with: version))
        }
        var versions: [String] = []
        var brought: [Section] = []
        var gaps: Set<AIToolsReleaseGap> = [.offeredVersion]
        var followsBrought = false
        for section in sections {
            switch section.owner {
            case .release(let version):
                versions.append(version)
                followsBrought = isBrought(version)
                guard followsBrought else { continue }
                brought.append(section)
                if section.hasText, comparison(of: candidate, with: version) == .equal { gaps.remove(.offeredVersion) }
            case .unclear(let version):
                if section.hasText, version.map(isBrought) ?? followsBrought { gaps.insert(.unclearText) }
            case .unreleased:
                followsBrought = false
            }
        }
        guard isOrdered(versions), brought.contains(where: \.hasText) else { return .notDescribed }
        return cut(brought.map { trimmed($0.lines) }.joined(separator: "\n\n"), gaps: gaps)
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

    /// The parts of the file in its order. The shallowest heading that is plainly a release sets the level
    /// of releases: a deeper one with a title of its own is text of the release above it. `nil` when a
    /// code block or a comment never ends, it cannot be told which releases a heading is about, or the
    /// task was cancelled.
    private static func sections(of text: String) -> [Section]? {
        guard let lines = headedLines(of: text) else { return nil }
        let headings = lines.compactMap(\.heading)
        let plainLevels = headings.filter { if case .release = $0.naming { true } else { false } }.map(\.level)
        let titledLevels = headings.filter { if case .titled = $0.naming { true } else { false } }.map(\.level)
        guard let releaseLevel = plainLevels.min() ?? titledLevels.min() else { return [] }

        var sections: [Section] = []
        var hasRelease = false
        var otherPartLevel: Int?
        for (line, heading) in lines {
            if let heading {
                if heading.naming == nil, hasRelease, heading.level < releaseLevel || !heading.isUsualBesideReleases {
                    otherPartLevel = min(heading.level, otherPartLevel ?? heading.level)
                }
                switch part(startedBy: heading, releaseLevel: releaseLevel) {
                case .undecidable: return nil
                case .text: break
                case .section(let owner):
                    if case .release = owner {
                        // Below or beside a heading that names something else, such as another package,
                        // the release may be that one's.
                        if let level = otherPartLevel, level <= heading.level { return nil }
                        hasRelease = true
                        otherPartLevel = nil
                    }
                    sections.append(Section(owner: owner, lines: []))
                }
            }
            if !sections.isEmpty { sections[sections.count - 1].lines.append(line) }
        }
        return sections
    }

    private enum Part {
        case section(Section.Owner)
        /// Belongs to the section above.
        case text
        case undecidable
    }

    private static func part(startedBy heading: ContentReleaseHeading, releaseLevel: Int) -> Part {
        if case .release(let version) = heading.naming { return .section(.release(version)) }
        guard heading.level <= releaseLevel else {
            // `### 1.1.1 - Fixes` may be a patch release of its own.
            if case .unclear = heading.naming { return .text }
            return heading.startsWithThreeNumbers ? .undecidable : .text
        }
        return switch heading.naming {
        case .release(let version), .titled(let version): .section(.release(version))
        case .unclear(let version): .section(.unclear(version))
        case .unreadable: .undecidable
        case nil: .section(heading.isUnreleased ? .unreleased : .unclear(nil))
        }
    }

    /// Every line but the link definitions, with the heading it is outside code and comments.
    private static func headedLines(of text: String) -> [(line: String, heading: ContentReleaseHeading?)]? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var headed: [(line: String, heading: ContentReleaseHeading?)] = []
        var fence: String?
        var isComment = false
        for (index, line) in lines.enumerated() {
            guard !Task.isCancelled else { return nil }
            let bare = line.drop(while: \.isWhitespace)
            var heading: ContentReleaseHeading?
            if let open = fence {
                if bare.hasPrefix(open), bare.allSatisfy({ $0 == open.first || $0.isWhitespace }) { fence = nil }
            } else if isComment {
                isComment = !line.contains("-->")
            } else if let opened = openedFence(bare) {
                fence = opened
            } else if ContentReleaseComment.staysOpen(after: Array(line.utf8)) {
                isComment = true
            } else if isLinkDefinition(line) {
                continue
            } else {
                heading = self.heading(at: index, of: lines)
            }
            headed.append((line, heading))
        }
        return fence == nil && !isComment ? headed : nil
    }

    /// The marks that end the code block this line opens.
    private static func openedFence(_ line: Substring) -> String? {
        guard let mark = line.first, mark == "`" || mark == "~" else { return nil }
        let marks = line.prefix { $0 == mark }
        guard marks.count >= 3, mark == "~" || !line.dropFirst(marks.count).contains("`") else { return nil }
        return String(marks)
    }

    private static func isLinkDefinition(_ line: String) -> Bool {
        let title = #"(?:\s+(?:"[^"]*"|'[^']*'|\([^()]*\)))?"#
        let pattern = #"^ {0,3}\[[^\]^][^\]]*\]:\s*(?:<[^<>]*>|(?=\S*[/#])[^\s<]\S*+)"# + title + #"\s*$"#
        return line.range(of: pattern, options: .regularExpression) != nil
    }

    /// A `#` heading, or a line of text underlined with `=` or `-`.
    private static func heading(at index: Int, of lines: [String]) -> ContentReleaseHeading? {
        let line = lines[index]
        if let marks = line.range(of: #"^ {0,3}#{1,6}(?=\s|$)"#, options: .regularExpression) {
            let title = line[marks.upperBound...].trimmingCharacters(in: .whitespaces)
            return ContentReleaseHeading(level: line[marks].filter { $0 == "#" }.count, title: title)
        }
        guard index + 1 < lines.count, index == 0 || isBlank(lines[index - 1]),
              let first = line.first, !first.isWhitespace, !"-*+>|".contains(first) else { return nil }
        let underline = lines[index + 1].trimmingCharacters(in: .whitespaces)
        guard let mark = underline.first, mark == "=" || mark == "-", underline.allSatisfy({ $0 == mark }) else { return nil }
        return ContentReleaseHeading(level: mark == "=" ? 1 : 2, title: line)
    }

    // MARK: - Versions

    private static func withoutTagPrefix(_ version: String) -> String {
        version.first == "v" || version.first == "V" ? String(version.dropFirst()) : version
    }

    /// Newest first or oldest first, with no version twice and none that has no place.
    private static func isOrdered(_ versions: [String]) -> Bool {
        let pairs = zip(versions, versions.dropFirst())
        return pairs.allSatisfy { isNewer($0, than: $1) } || pairs.allSatisfy { isNewer($1, than: $0) }
    }

    private static func isNewer(_ version: String, than other: String) -> Bool {
        comparison(of: version, with: other) == .newer
    }

    /// The same order as the comparison that found the update.
    private static func comparison(of version: String, with other: String) -> AIToolsComparison {
        AIToolsComparator.compare(
            [AIToolsInstalledFacts(version: other, gitCommitSha: nil)],
            with: .offers(.version(version), from: .pluginManifest),
            catalogDate: nil
        ).comparison
    }

    // MARK: - Text

    private static func isBlank(_ line: String) -> Bool {
        line.allSatisfy(\.isWhitespace)
    }

    private static func trimmed(_ lines: [String]) -> String {
        lines.reversed().drop(while: isBlank).reversed().joined(separator: "\n")
    }

    private static func cut(_ text: String, gaps: Set<AIToolsReleaseGap>) -> AIToolsReleaseText {
        guard text.count > characterLimit else { return .described(text, isCut: false, gaps: gaps) }
        let start = text.prefix(characterLimit + 1)
        let kept = start.lastIndex(of: "\n").map { start[..<$0] } ?? text.prefix(characterLimit)
        return .described(String(kept), isCut: true, gaps: gaps)
    }
}
