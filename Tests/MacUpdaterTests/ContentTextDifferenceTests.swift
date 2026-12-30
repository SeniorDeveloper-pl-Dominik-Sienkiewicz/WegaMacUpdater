import Foundation
import Testing
@testable import MacUpdaterCore

/// The words of the changed files an update would bring, within limits that bad content cannot pass.
@Suite("Telling how the text of changed files differs")
struct ContentTextDifferenceTests {
    private typealias Line = AIToolsTextLine
    private typealias FileText = AIToolsFileText

    @Test func addedChangedAndRemovedFilesAreListedByPathAndEqualOnesAreNot() throws {
        let fixture = try Fixture(
            installed: ["b.md": "one\ntwo\n", "c/old.sh": "bye\n", "same.md": "same\n"],
            target: ["b.md": "one\n2\n", "a/new.py": "hi\n", "same.md": "same\n"]
        )

        let result = try fixture.compare()

        #expect(result.isComplete)
        #expect(result.files == [
            FileText(name: "a/new.py", kind: .added, content: .lines([Line(.added, "hi")], isCut: false)),
            FileText(name: "b.md", kind: .changed, content: .lines(
                [Line(.same, "one"), Line(.removed, "two"), Line(.added, "2")], isCut: false
            )),
            FileText(name: "c/old.sh", kind: .removed, content: .lines([Line(.removed, "bye")], isCut: false)),
        ])
    }

    @Test func unchangedLinesFarFromAChangeAreOneGap() throws {
        let old = (1...30).map { "l\($0)" }
        var new = old
        new[4] = "five"
        new[24] = "twentyfive"
        let fixture = try Fixture(installed: ["f": text(old)], target: ["f": text(new)])

        let lines = try fixture.lines(of: "f")

        #expect(lines.map(\.text) == [
            "l2", "l3", "l4", "l5", "five", "l6", "l7", "l8", "",
            "l22", "l23", "l24", "l25", "twentyfive", "l26", "l27", "l28",
        ])
        #expect(lines.filter { $0.kind == .gap }.count == 1)
    }

    @Test(arguments: [
        ("a\nb\n", "a\r\nb\r\n", ["-a", "-b", "+a␍", "+b␍"]),
        ("a\nb\n", "a\nb", [" a", "-b", "+b⊘"]),
        ("a\r\nb\r\n", "a\r\nc\r\n", [" a", "-b", "+c"]),
    ])
    func aChangeOfLineEndingsNeverReadsAsNoDifference(old: String, new: String, expected: [String]) throws {
        let fixture = try Fixture(installed: ["f": old], target: ["f": new])
        let marks: [AIToolsTextLine.Kind: String] = [.same: " ", .added: "+", .removed: "-", .gap: "~"]

        #expect(try fixture.lines(of: "f").map { (marks[$0.kind] ?? "") + $0.text } == expected)
    }

    @Test func bytesThatAreNotTextAreSaidToBeSo() throws {
        let fixture = try Fixture(installed: ["latin": "a", "nul": "a"], target: ["latin": "a", "nul": "a\0b"])
        try Data([0xFF, 0xFE, 0x41]).write(to: fixture.target.appending(path: "latin"))

        #expect(try fixture.compare().files.map(\.content) == [.notText, .notText])
    }

    @Test func aFileOverItsByteOrLineLimitIsTooLarge() throws {
        let fixture = try Fixture(
            installed: ["bytes": "a", "lines": "a"],
            target: ["bytes": String(repeating: "a", count: 101), "lines": String(repeating: "\n", count: 11)]
        )
        var limits = ContentTextDifference.Limits()
        limits.fileBytes = 100
        limits.fileLines = 10

        let result = try fixture.compare(limits)

        #expect(result.isComplete)
        #expect(result.files.map(\.content) == [.tooLarge, .tooLarge])
    }

    @Test func aRewriteOverTheShownLinesKeepsBothSidesAndSaysItIsCut() throws {
        let fixture = try Fixture(
            installed: ["f": text((1...50).map { "old\($0)" })],
            target: ["f": text((1...50).map { "new\($0)" })]
        )
        var limits = ContentTextDifference.Limits()
        limits.shownLines = 6

        #expect(try fixture.compare(limits).files.map(\.content) == [.lines([
            Line(.removed, "old1"), Line(.removed, "old2"), Line(.removed, "old3"),
            Line(.added, "new1"), Line(.added, "new2"), Line(.added, "new3"),
        ], isCut: true)])
    }

    @Test func aVeryLongLineIsCutBetweenCharacters() throws {
        let fixture = try Fixture(
            installed: ["k": "k"], target: ["k": "k", "f": "abż" + String(repeating: "x", count: 100_000)]
        )
        var limits = ContentTextDifference.Limits()
        limits.lineBytes = 3

        #expect(try fixture.compare(limits).files.map(\.content) == [.lines([Line(.added, "ab")], isCut: true)])
    }

    @Test func theTotalOutputIsBoundedAndTheFilesLeftOutOfItAreStillListed() throws {
        let fixture = try Fixture(installed: ["k": "k"], target: ["k": "k", "a": "12345\n", "b": "12345\n"])
        var limits = ContentTextDifference.Limits()
        limits.outputBytes = 8

        let result = try fixture.compare(limits)

        #expect(result.isComplete)
        #expect(result.files.map(\.content) == [
            .lines([Line(.added, "12345")], isCut: false),
            .lines([], isCut: true),
        ])
    }

    @Test func moreChangedFilesThanTheLimitOrMoreBytesThanTheLimitMakeItIncomplete() throws {
        let fixture = try Fixture(installed: ["k": "k"], target: ["k": "k", "a": "1", "b": "2"])
        var few = ContentTextDifference.Limits()
        few.files = 1
        var short = ContentTextDifference.Limits()
        short.readBytes = 1

        for limits in [few, short] {
            let result = try fixture.compare(limits)
            #expect(result.files.map(\.name) == ["a"])
            #expect(!result.isComplete)
        }
    }

    @Test func aFileThatCannotBeReadMakesTheResultIncomplete() throws {
        let fixture = try Fixture(installed: ["k": "k", "f": "1"], target: ["k": "k", "f": "2", "g": "new"])
        try FileManager.default.setAttributes(
            [.posixPermissions: 0], ofItemAtPath: fixture.target.appending(path: "f").path
        )

        let result = try fixture.compare()

        #expect(result.files.map(\.name) == ["g"])
        #expect(!result.isComplete)
    }

    @Test func aWalkCutShortNeverShowsAnUnlistedFileAsRemoved() throws {
        let fixture = try Fixture(installed: ["a": "1", "b": "1"], target: ["0": "new", "a": "1", "b": "1"])
        var limits = ContentTextDifference.Limits()
        limits.entries = 2

        let result = try fixture.compare(limits)

        #expect(result.files.map(\.kind) == [.added])
        #expect(!result.isComplete)
    }

    @Test func theNamesAreThoseOfTheComparisonOfContent() throws {
        let fixture = try Fixture(installed: ["skills/a/run.sh": "1"], target: ["skills/a/run.sh": "2"])

        let changes = ContentComparison.changes(
            from: try fixture.folder(fixture.installed), to: try fixture.folder(fixture.target), files: fixture.files
        )

        #expect(try fixture.compare().files.map(\.name) == changes.changes.map(\.name))
    }

    @Test(arguments: [(1, 2), (2, 1)])
    func theEditsRebuildBothSides(old: Int, new: Int) throws {
        let before = (0..<200).map { $0 % (7 + old) }
        let after = (0..<230).map { $0 % (7 + new) }
        var steps = 1_000_000

        let edits = try #require(ContentTextDifference.edits(from: before, to: after, limit: 1_000, steps: &steps))

        var rebuiltOld: [Int] = []
        var rebuiltNew: [Int] = []
        for edit in edits {
            switch edit {
            case .same(let index):
                rebuiltOld.append(before[index])
                rebuiltNew.append(before[index])
            case .removed(let index): rebuiltOld.append(before[index])
            case .added(let index): rebuiltNew.append(after[index])
            }
        }
        #expect(rebuiltOld == before)
        #expect(rebuiltNew == after)
    }

    @Test func theWorkStaysWithinTheEditLimitForSidesWithNothingOrAlmostEverythingAlike() {
        let count = 20_000
        let edits = 100
        let unlike = (Array(0..<count), Array(count..<2 * count))
        let alike = (Array(repeating: 0, count: count), [1] + Array(repeating: 0, count: count - 2) + [2])

        for (old, new, bound) in [
            (unlike.0, unlike.1, (edits + 1) * (edits + 2) / 2),
            (alike.0, alike.1, (2 * edits + 1) * count),
        ] {
            var steps = Int.max
            _ = ContentTextDifference.edits(from: old, to: new, limit: edits, steps: &steps)
            #expect(Int.max - steps <= bound)
            #expect(Int.max - steps > 0)
        }
    }

    @Test func spentStepsGiveNoEditsAndTheFileShowsBothSidesWhole() throws {
        var steps = 1
        #expect(ContentTextDifference.edits(from: [1, 2, 3], to: [3, 2, 1], limit: 10, steps: &steps) == nil)
        #expect(steps == 0)
        let fixture = try Fixture(installed: ["f": "a\nb\nc\n"], target: ["f": "c\nb\na\n"])
        var limits = ContentTextDifference.Limits()
        limits.steps = 1

        #expect(try fixture.lines(of: "f", limits).map(\.kind) == [.removed, .removed, .removed, .added, .added, .added])
    }

    private func text(_ lines: [String]) -> String {
        lines.map { $0 + "\n" }.joined()
    }

    private struct Fixture {
        let installed: URL
        let target: URL
        let files: ClaudeProfileFiles

        init(installed old: [String: String], target new: [String: String]) throws {
            let root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            installed = root.appending(path: "installed", directoryHint: .isDirectory)
            target = root.appending(path: "target", directoryHint: .isDirectory)
            files = ClaudeProfileFiles(root: root)
            for (folder, contents) in [(installed, old), (target, new)] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for (path, content) in contents {
                    let file = folder.appending(path: path)
                    try FileManager.default.createDirectory(
                        at: file.deletingLastPathComponent(), withIntermediateDirectories: true
                    )
                    try Data(content.utf8).write(to: file)
                }
            }
        }

        func folder(_ url: URL) throws -> ClaudeProfileFiles.Folder {
            try files.folder(at: url.path)
        }

        func compare(
            _ limits: ContentTextDifference.Limits = .standard
        ) throws -> (files: [AIToolsFileText], isComplete: Bool) {
            ContentTextDifference.files(from: try folder(installed), to: try folder(target), files: files, limits: limits)
        }

        func lines(of name: String, _ limits: ContentTextDifference.Limits = .standard) throws -> [AIToolsTextLine] {
            guard case .lines(let lines, _) = try compare(limits).files.first(where: { $0.name == name })?.content else {
                return []
            }
            return lines
        }
    }
}
