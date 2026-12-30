import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("The author's release description in the new content")
struct ContentReleaseTextTests {
    @Test func onlyTheSectionsNewerThanTheInstalledVersionUpToTheNewOneAreGiven() throws {
        let changelog = """
        # Changelog

        All notable changes.

        ## [Unreleased]
        - not yet

        ## [1.3.0] - 2026-03-01
        - too new

        ## [1.2.0](https://example.com/compare) (2026-02-01)

        ### Added
        - two

        ## v1.1.0
        - one

        ## Version 1.0.0 - 2026-01-01
        - installed

        [1.2.0]: https://example.com/1.2.0
        """

        let expected = """
        ## [1.2.0](https://example.com/compare) (2026-02-01)

        ### Added
        - two

        ## v1.1.0
        - one
        """
        #expect(try read(["CHANGELOG.md": changelog]) == .described(expected, isCut: false))
        #expect(try read(["changelog.MD": changelog], installed: "v1.0.0", candidate: "v1.2.0") == .described(expected, isCut: false))
    }

    @Test func theOldestSectionLeavesOutTheLinkDefinitionsBelowIt() throws {
        let changelog = "## 1.1.0\n- one\n\n[1.1.0]: https://example.com/1.1.0\n"

        #expect(try read(["CHANGELOG.md": changelog]) == .described("## 1.1.0\n- one", isCut: false))
    }

    private struct Shape {
        let file: String
        let text: String
        let expected: String

        init(_ file: String, _ text: String, _ expected: String) {
            (self.file, self.text, self.expected) = (file, text, expected)
        }
    }

    @Test func otherShapesOfAChangelogAreRead() throws {
        let cases = [
            Shape("CHANGES", "1.2.0\n-----\n- two\n\n1.0.0\n-----\n- old\n", "1.2.0\n-----\n- two"),
            Shape("changelog.txt", "## 1.0.0\n- old\n## 1.1.0\n- one\n## 1.2.0\n- two\n## 1.3.0\n- new\n", "## 1.1.0\n- one\n\n## 1.2.0\n- two"),
            Shape("CHANGELOG.md", "# 1.2.0\n- minor\n## 1.1.1\n- patch\n# 1.0.0\n- old\n", "# 1.2.0\n- minor\n\n## 1.1.1\n- patch"),
            Shape("CHANGELOG.md", "\u{FEFF}## 1.1.0\r\n- one\u{1B}[31m \u{202E}x\r\n", "## 1.1.0\n- one[31m x"),
        ]
        for row in cases {
            #expect(try read([row.file: row.text]) == .described(row.expected, isCut: false), "\(row.text)")
        }
    }

    @Test func aPreReleaseCountsByItsPlaceInTheOrder() throws {
        let changelog = "## 2.0.0\n- final\n## 2.0.0-beta.2\n- second\n## 2.0.0-beta.1\n- first\n## 1.0.0\n- old\n"

        #expect(try read(["CHANGELOG.md": changelog], candidate: "2.0.0-beta.2")
            == .described("## 2.0.0-beta.2\n- second\n\n## 2.0.0-beta.1\n- first", isCut: false))
        #expect(try read(["CHANGELOG.md": changelog], installed: "2.0.0-beta.2", candidate: "2.0.0")
            == .described("## 2.0.0\n- final", isCut: false))
    }

    @Test func headingsInsideCodeAndCommentsAreNotHeadings() throws {
        let section = "## 1.1.0\n```md\n## 1.0.0\n~~~\n```\n~~~~\n## 9.0.0\n~~~~\n- one"
        let changelog = "<!--\n## 0.0.0\n-->\n\(section)\n## 1.0.0\n- old\n"

        #expect(try read(["CHANGELOG.md": changelog]) == .described(section, isCut: false))
    }

    @Test func nothingIsGuessed() throws {
        let cases: [(name: String, text: String)] = [
            ("no version heading", "# Changelog\n- something new\n"),
            ("nothing between the versions", "## 1.0.0\n- old\n## 0.9.0\n- older\n"),
            ("headings without any text", "## 1.1.0\n\n## 1.0.0\n- old\n"),
            ("unordered", "## 1.1.0\n- one\n## 1.3.0\n- three\n## 1.0.0\n- old\n"),
            ("the same version twice", "## 1.1.0\n- one\n## v1.1.0\n- again\n"),
            ("a version without an order", "## 1.1.0\n- one\n## 1.01.0\n- what\n"),
            ("a range of versions", "## 1.1.0 - 1.4.0\n- many\n"),
            ("a code block that never ends", "## 1.1.0\n```\n## 1.0.0\n- old\n"),
            ("a date as a heading", "## 2026-02-01\n- new\n"),
        ]
        for row in cases {
            #expect(try read(["CHANGELOG.md": row.text]) == .notDescribed, "\(row.name)")
        }
        let good = ["CHANGELOG.md": "## 1.1.0\n- one\n"]
        #expect(try read(good, installed: nil) == .notDescribed)
        #expect(try read(good, candidate: nil) == .notDescribed)
        #expect(try read(good, installed: "1.1.0", candidate: "1.1.0") == .notDescribed)
        #expect(try read(good, installed: "one", candidate: "1.1.0") == .notDescribed)
        #expect(try read(["README.md": "## 1.1.0\n- one\n"]) == .notDescribed)
        #expect(try read(["docs/CHANGELOG.md": "## 1.1.0\n- one\n"]) == .notDescribed)
        #expect(try read(["CHANGELOG.md": "## 1.1.0\n- one\n", "CHANGES.md": "## 1.1.0\n- two\n"]) == .notDescribed)
    }

    @Test func aFileThatCannotBeReadAsTextIsUnreadable() throws {
        #expect(try read(["CHANGELOG.md": "## 1.1.0\n- \0\n"]) == .unreadable)
        #expect(try read([:]) { fixture in
            try fixture.write("## 1.1.0\n- one\n", to: "elsewhere.md")
            try fixture.link("plugin/CHANGELOG.md", to: fixture.home.appending(path: "elsewhere.md"))
        } == .unreadable)
        #expect(try read([:]) { fixture in
            try fixture.write("x", to: "plugin/CHANGELOG.md")
            try Data([0x23, 0x23, 0xFF, 0xFE]).write(to: fixture.home.appending(path: "plugin/CHANGELOG.md"))
        } == .unreadable)
        #expect(try read([:]) { fixture in
            try fixture.write("x", to: "plugin/CHANGELOG.md")
            let file = try FileHandle(forWritingTo: fixture.home.appending(path: "plugin/CHANGELOG.md"))
            try file.truncate(atOffset: 17 * 1024 * 1024)
            try file.close()
        } == .unreadable)
    }

    @Test func aLongDescriptionIsCutAtALine() throws {
        let line = "- " + String(repeating: "a", count: 98)
        let changelog = "## 1.1.0\n" + String(repeating: line + "\n", count: 400)

        guard case .described(let text, let isCut) = try read(["CHANGELOG.md": changelog]) else {
            Issue.record("not described")
            return
        }
        #expect(isCut)
        #expect(text.count <= 20_000)
        #expect(text.hasSuffix(line))
    }

    private func read(
        _ contents: [String: String],
        installed: String? = "1.0.0",
        candidate: String? = "1.2.0",
        arrange: (ClaudeProfileFixture) throws -> Void = { _ in }
    ) throws -> AIToolsReleaseText {
        let fixture = try ClaudeProfileFixture("release-text")
        defer { fixture.tearDown() }
        try fixture.write("{}", to: "plugin/plugin.json")
        for (name, text) in contents {
            try fixture.write(text, to: "plugin/\(name)")
        }
        try arrange(fixture)
        let files = ClaudeProfileFiles(root: fixture.home)
        let folder = try files.folder(at: fixture.home.appending(path: "plugin").path)
        return ContentReleaseText.read(in: folder, files: files, installedVersion: installed, candidateVersion: candidate)
    }
}
