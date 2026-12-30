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

        #expect(try fixture.compare(limits).files.map(\.content) == [.lines([Line(.added, "ab…", marks: [.cut])], isCut: false)])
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

    @Test(arguments: [
        ".mcp.json", "a/.MCP.json", ".lsp.json", ".claude-plugin/plugin.json", "hooks/hooks.json", "monitors/monitors.json",
        "settings.json", ".claude/settings.local.json", "a/b/.env", ".Env.Local", "prod.env", ".envrc", ".npmrc", "a/.netrc", "_netrc",
        ".pypirc", ".git-credentials", ".aws/credentials", ".ssh/config", "certs/Server.PEM", "server.key", "a/id_ed25519", "store.p12",
        "deploy.yaml", "app.toml", "secrets.txt", "settings.json.bak", ".mcp.json~", "secrets/prod.txt",
        ".env-prod", ".env_local", "settings.json_bak", "env", "token.txt", "api_key.txt", "apiKey.txt", "aws_credentials",
        "secrets.py", "old-id_rsa", ".npmrc-old", "kube-config",
    ])
    func aFileThatCanHoldKeysIsListedWithoutItsContent(_ path: String) throws {
        let old = ["k": "k", path: "OLD=1\n"], new = ["k": "k", path: "NEW=1\n"]
        for (installed, target, kind) in [
            (old, new, AIToolsContentChange.Kind.changed), (["k": "k"], new, .added), (old, ["k": "k"], .removed),
        ] {
            let result = try Fixture(installed: installed, target: target).compare()
            #expect(result.files == [FileText(name: path, kind: kind, content: .withheld)])
            #expect(result.isComplete)
        }
    }

    @Test(arguments: [
        "README.md", "hooks/run.sh", "src/config.ts", "vite.config.js", "tokenizer.py", "environment.md", "skills/keys/SKILL.md", "Makefile",
        "token-counter.py", "keyboard.ts", "secret-scanning/SKILL.md", "api-key.md", "environment.txt", "monkey", "LICENSE",
    ])
    func aFileOfAnotherKindIsShown(_ path: String) throws {
        let fixture = try Fixture(installed: ["k": "k"], target: ["k": "k", path: "a\n"])

        #expect(try fixture.compare().files.map(\.content) == [.lines([Line(.added, "a")], isCut: false)])
    }

    @Test func aFileTheManifestNamesAsConfigurationIsWithheldWhateverItsName() throws {
        let manifest = #"{"name": "p", "mcpServers": "./parts/../Servers.txt"}"#
        let fixture = try Fixture(
            installed: [".claude-plugin/plugin.json": manifest, "Servers.txt": "{}", "parts/a": "a"],
            target: [".claude-plugin/plugin.json": manifest, "Servers.txt": #"{"mcpServers": {}}"#, "parts/a": "a"]
        )

        #expect(try fixture.compare().files == [FileText(name: "Servers.txt", kind: .changed, content: .withheld)])
    }

    @Test func aLinkDoesNotShowAWithheldFileUnderAnotherName() throws {
        let fixture = try Fixture(installed: [".env": "A=1"], target: [".env": "A=1"])
        try FileManager.default.createSymbolicLink(
            atPath: fixture.target.appending(path: "notes.md").path, withDestinationPath: ".env"
        )

        #expect(try fixture.compare().files == [FileText(name: "notes.md", kind: .added, content: .withheld)])
    }

    @Test(arguments: [(".aws/work", "a.md", ".aws/work"), ("Servers.txt", "a.md", "Servers.txt"), (".aws/work", "docs", ".aws")])
    func aLinkIsJudgedByTheWholePlaceItLeadsTo(file: String, link: String, destination: String) throws {
        let content = [
            ".claude-plugin/plugin.json": #"{"name": "p", "mcpServers": "./Servers.txt"}"#, "Servers.txt": "{}", ".aws/work": "a",
        ]
        let fixture = try Fixture(installed: content, target: content)
        try FileManager.default.createSymbolicLink(
            atPath: fixture.target.appending(path: link).path, withDestinationPath: destination
        )

        let files = try fixture.compare().files

        #expect(files.count == 1)
        #expect(files.allSatisfy { $0.name.hasPrefix(link) && $0.content == .withheld })
    }

    @Test(arguments: [".env", "Servers.txt"])
    func whatAWithheldNameLeadsToIsWithheldUnderItsOwnNameToo(_ link: String) throws {
        let manifest = #"{"name": "p", "mcpServers": "./Servers.txt"}"#
        let fixture = try Fixture(
            installed: [".claude-plugin/plugin.json": manifest, "Plain.txt": "{}"],
            target: [".claude-plugin/plugin.json": manifest, "Plain.txt": #"{"mcpServers": {}}"#]
        )
        for folder in [fixture.installed, fixture.target] {
            try FileManager.default.createSymbolicLink(atPath: folder.appending(path: link).path, withDestinationPath: "Plain.txt")
        }

        #expect(try fixture.compare().files == [link, "Plain.txt"].sorted().map {
            FileText(name: $0, kind: .changed, content: .withheld)
        })
    }

    @Test(arguments: ["", "RSA ", "OPENSSH "], [true, false])
    func aFileWithAPrivateKeyOnEitherSideIsWithheld(_ type: String, isInstalled: Bool) throws {
        let key = "k='-----BEGIN \(type)PRIVATE" + " KEY-----\nMIIabc\n'\n"
        let fixture = try Fixture(
            installed: ["run.sh": isInstalled ? key : "a\n"], target: ["run.sh": isInstalled ? "a\n" : key]
        )

        #expect(try fixture.compare().files.map(\.content) == [.withheld])
    }

    @Test func whatHasTheShapeOfAKnownKeyIsMaskedAndTheCodeAroundItIsNot() throws {
        let key = "ghp_" + String(repeating: "a1", count: 18)
        let code = "token = os.environ[\"API_TOKEN\"]; password=$(curl https://example.com/?q=1 -o /tmp/a)"
        let fixture = try Fixture(
            installed: ["run.sh": "curl -H 'X: \(key)' https://example.com/a\n"], target: ["run.sh": "\(code)\n"]
        )

        #expect(try fixture.lines(of: "run.sh") == [
            Line(.removed, "curl -H 'X: [secret]' https://example.com/a", marks: [.masked]), Line(.added, code),
        ])
    }

    @Test func aKeyIsMaskedBeforeALongLineIsCutInsideIt() throws {
        let key = "ghp_" + String(repeating: "a1", count: 18)
        let fixture = try Fixture(installed: ["k": "k"], target: ["k": "k", "f": "x=\(key)"])
        var limits = ContentTextDifference.Limits()
        limits.lineBytes = 12

        #expect(try fixture.lines(of: "f", limits) == [Line(.added, "x=[secret]", marks: [.masked])])
    }

    @Test(arguments: ["gho_\(String(repeating: "b2", count: 18))", "github_pat_\(String(repeating: "c3", count: 20))",
                      "xoxb-\(String(repeating: "4", count: 12))", "sk-\(String(repeating: "d5", count: 20))",
                      "AKIA\(String(repeating: "E6", count: 8))", "eyJhbGciOiJI.eyJzdWIiOiIx.\(String(repeating: "f7", count: 200))"])
    func everyKindOfKeyIsMasked(_ key: String) {
        #expect(ContentTextDifference.masked(key) == "[secret]")
    }

    @Test(arguments: ["z", "\r"])
    func aChangeFarIntoALongLineIsShown(_ end: String) throws {
        let start = String(repeating: "ż", count: 700)
        let fixture = try Fixture(
            installed: ["f": "\(start)old\(start)\n"], target: ["f": "short\n\(start)new\(start)\(end)\nb\n"]
        )

        guard case .lines(let lines, let isCut) = try fixture.compare().files.first?.content else {
            Issue.record("no lines")
            return
        }

        #expect(!isCut)
        let long = lines.filter { $0.marks.contains(.cut) }
        #expect(long.map(\.kind) == [.removed, .added])
        #expect(long.first?.text.contains("żoldż") == true)
        #expect(long.last?.text.contains("żnewż") == true)
        #expect(long.allSatisfy { $0.text.hasPrefix("…ż") && $0.text.contains("ż…") && !$0.text.contains("\u{FFFD}") })
    }

    @Test func aLongLineThatDiffersOnlyInItsEndingShowsItsEnd() throws {
        let line = String(repeating: "x", count: 2_000)
        let lines = try Fixture(installed: ["f": line + "\n"], target: ["f": line]).lines(of: "f")

        #expect(lines.map(\.marks) == [[.cut], [.cut, .missingNewline]])
        #expect(lines.last?.text.hasSuffix("x⊘") == true)
    }

    @Test func aComparisonGivenUpSaysThatKeptLinesMayBeShownAsChanged() throws {
        var limits = ContentTextDifference.Limits()
        limits.edits = 1
        let shared = try Fixture(installed: ["f": "a\nb\nc\n"], target: ["f": "c\nb\na\n"])
        let unlike = try Fixture(installed: ["f": "a\nb\nc\n"], target: ["f": "1\n2\n3\n"])

        #expect(try shared.compare(limits).files.map(\.mayShowKeptLines) == [true])
        #expect(try shared.compare().files.map(\.mayShowKeptLines) == [false])
        #expect(try unlike.compare(limits).files.map(\.mayShowKeptLines) == [false])
    }

    @Test func aCancelledRunStopsAndNeverSaysItIsComplete() async throws {
        let fixture = try Fixture(installed: ["f": "a\n"], target: ["f": "b\n"])
        let run = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            var steps = 1_000
            let edits = ContentTextDifference.edits(from: [1, 2], to: [2, 1], limit: 10, steps: &steps)
            return (try fixture.compare(), edits)
        }

        let (result, edits) = try await run.value

        #expect(result.files.isEmpty)
        #expect(!result.isComplete)
        #expect(edits == nil)
    }

    @Test func aMarkIsToldApartFromTheSameCharacterInTheFile() throws {
        let fixture = try Fixture(installed: ["f": "a\nb\n"], target: ["f": "a\r\n␍\rb⊘\n"])

        #expect(try fixture.lines(of: "f") == [
            Line(.removed, "a"), Line(.removed, "b"), Line(.added, "a␍", marks: [.carriageReturn]), Line(.added, "␍\rb⊘"),
        ])
        let unended = try Fixture(installed: ["f": "a\n"], target: ["f": "a"])
        #expect(try unended.lines(of: "f") == [Line(.removed, "a"), Line(.added, "a⊘", marks: [.missingNewline])])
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
