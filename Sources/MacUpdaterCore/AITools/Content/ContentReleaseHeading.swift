import Foundation

/// A heading of a changelog and what its title says about a version.
struct ContentReleaseHeading {
    enum Naming: Equatable {
        /// Nothing beside the version but links, dates, bracketed notes, a yanked mark or signs.
        case release(String)
        /// A version set apart from a title, as in `1.2.0 - The big one`.
        case titled(String)
        /// A version that runs on into words, as in `1.9 migration notes`: a release or a topic.
        case unclear(String)
        /// Several versions, or a number that is not a version.
        case unreadable
    }

    let level: Int
    let title: String
    /// `nil` when the title does not start with a version.
    let naming: Naming?

    init(level: Int, title: String) {
        self.level = level
        self.title = title
        naming = Self.naming(of: title)
    }

    var startsWithThreeNumbers: Bool {
        Self.matches(title, Self.start + #"\d+\.\d+\.\d"#)
    }

    var isUnreleased: Bool {
        Self.matches(title, #"^\[?unreleased\b"#)
    }

    /// A heading that groups changes or announces the next release, and so names no other package.
    var isUsualBesideReleases: Bool {
        let words = title.lowercased().replacing("\u{2019}", with: "'").split { !$0.isLetter && $0 != "'" }
        return isUnreleased || Self.usualTitles.contains(words.joined(separator: " "))
    }

    private static let usualTitles: Set<String> = [
        "added", "changed", "deprecated", "removed", "fixed", "security",
        "breaking", "breaking changes", "bug fixes", "changes", "code refactoring", "continuous integration",
        "contributors", "dependencies", "documentation", "enhancements", "features", "fixes", "highlights",
        "improvements", "internal changes", "migration", "migration guide", "migration notes", "miscellaneous chores",
        "new contributors", "new features", "notes", "other changes", "performance", "performance improvements",
        "reverts", "upcoming", "upgrade notes", "what's changed", "what's new",
    ]

    // MARK: - Patterns

    private static let start = #"^\[?(?:(?:version|release)\s+)?v?"#
    private static let number = #"\d+\.\d+(?:\.\d+)?(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?"#
    private static let numberEnd = #"(?=\.?(?:$|\s)|[^0-9A-Za-z.+_-])"#

    private static let month = "(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*"
    private static let dayOrMonthFirst = #"\d{1,2}[-./]\d{1,2}[-./]\d{4}"#
    private static let date = #"(?<![\p{L}\p{N}])(?:"# + [
        #"\d{4}[-./]\d{1,2}[-./]\d{1,2}"#,
        #"\d{4}[-/]\d{1,2}"#,
        dayOrMonthFirst,
        #"\d{1,2}(?:st|nd|rd|th)?\.?\s+"# + month + #"\.?,?\s+\d{4}"#,
        month + #"\.?\s+(?:\d{1,2}(?:st|nd|rd|th)?,?\s+)?\d{4}"#,
    ].joined(separator: "|") + #")(?![\p{L}\p{N}])"#
    private static let onlyNotes =
        #"^(?:[^\p{L}\p{N}()\[\]]|\]|\([^()]*\)|\[[^\[\]]*\]|\byanked\b|"# + date + ")*$"
    private static let setApart = #"^[\]\s]*(?:[-–—:|(\[]|"# + date + ")"

    private static func naming(of title: String) -> Naming? {
        guard matches(title, start + #"\d+\.\d+"#) else { return nil }
        guard let found = title.range(of: start + number + numberEnd, options: [.regularExpression, .caseInsensitive]),
              let version = title[found].range(of: number, options: .regularExpression).map({ String(title[found][$0]) }),
              !isRange(version) else { return .unreadable }
        let rest = String(title[found.upperBound...])
        if namesAnotherVersion(rest, after: version) { return .unreadable }
        if matches(rest, onlyNotes) { return .release(version) }
        return matches(rest, setApart) ? .titled(version) : .unclear(version)
    }

    /// `1.1.0-1.4.0` is also a valid pre-release. Only one below its own version, such as
    /// `1.2.0-0.3.7`, is certain not to be a range.
    private static func isRange(_ version: String) -> Bool {
        guard matches(version, #"^[0-9.]+-v?\d{1,3}\.\d"#) else { return false }
        return version.hasPrefix("0.") || !matches(version, #"^[0-9.]+-v?0\."#)
    }

    private static func namesAnotherVersion(_ rest: String, after version: String) -> Bool {
        let isCalendarVersion = matches(version, #"^\d{4}\."#)
        let digits = isCalendarVersion ? #"\d{1,4}"# : #"\d{1,3}"#
        let link = #"^(?:[\]\s]|\([^()]*\))*"#
        let joint = #"(?:[-–—,/&+]|\.{2,}|(?:to|and|or|through|until)\s)\s*"#
        return matches(rest, link + joint + "(?!" + dayOrMonthFirst + #")\[?v?"# + digits + #"\.\d"#)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
