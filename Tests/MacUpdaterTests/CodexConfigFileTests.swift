import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Reading the configuration of Codex")
struct CodexConfigFileTests {
    private static func decode(_ text: String) -> [String: CodexConfigValue]? {
        CodexConfigFile.decode(Data(text.utf8))
    }

    @Test func tablesKeepTheirNamesAndValues() {
        let config = Self.decode(#"""
        model = "sample" # a comment
        limits.depth = 3

        [plugins."tool@catalog"]
        enabled = true

        [ mcp_servers . 'docs.v1' ]
        command = 'C:\bin' # not an escape
        args = [
          "-y", # the first
          "sample#1", [ ], 1.5,
        ]
        env = { TOKEN = "a\"b", "other key" = false }

        [mcp_servers."docs.v1".tools]
        when = 2026-12-29T10:00:00Z

        [[hooks.stop]]
        name = "first"
        [[hooks.stop]]
        name = "second"
        [hooks.stop.more]
        deep = true
        """#)

        #expect(config?["model"] == .string("sample"))
        #expect(config?["limits"] == .table(["depth": .other]))
        #expect(config?["plugins"] == .table(["tool@catalog": .table(["enabled": .bool(true)])]))
        #expect(config?["mcp_servers"] == .table(["docs.v1": .table([
            "command": .string(#"C:\bin"#),
            "args": .array([.string("-y"), .string("sample#1"), .array([]), .other]),
            "env": .table(["TOKEN": .string(#"a"b"#), "other key": .bool(false)]),
            "tools": .table(["when": .other]),
        ])]))
        #expect(config?["hooks"] == .table(["stop": .array([
            .table(["name": .string("first")]),
            .table(["name": .string("second"), "more": .table(["deep": .bool(true)])]),
        ])]))
    }

    @Test func stringsFollowTheRulesOfToml() {
        let rows: [(written: String, read: String)] = [
            (#""tab\t, line\n, \\ and \u0041""#, "tab\t, line\n, \\ and A"),
            (#"'as \n written'"#, #"as \n written"#),
            ("\"\"\"\nfirst\n[not.a.table]\n\"quoted\" \\\n   joined\"\"\"", "first\n[not.a.table]\n\"quoted\" joined"),
            ("'''\r\nraw \\n\r\n'''", "raw \\n\r\n"),
            (#""""ends in a quote"""""#, "ends in a quote\""),
            (#""""#, ""),
        ]
        for row in rows {
            #expect(Self.decode("text = \(row.written)\r\nafter = true") == [
                "text": .string(row.read), "after": .bool(true),
            ], "\(row.written)")
        }
    }

    @Test func damagedFileGivesNothingInsteadOfAPart() {
        #expect(Self.decode("") == [:])
        let deep = String(repeating: "[", count: 10_000)
        for text in [
            "a = ", "a = \"open", "a = \"\"\"open", "a = [1, 2", "a = { b = 1", "[a", "a", "= 1", "a = 1 b = 2",
            "a = yes", "a = 1\na = 2", "a = 1\n[a]\nb = 2", "[a]\nb = 1\n[a]\nc = 2", #"a = "\q""#, "a = \"two\nlines\"",
            "a = \(deep)",
        ] {
            #expect(Self.decode("good = 1\n" + text) == nil, "\(text.prefix(40))")
        }
        #expect(CodexConfigFile.decode(Data([0x61, 0x3D, 0x22, 0xFF, 0x22])) == nil)
    }
}
