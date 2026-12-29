import Testing
@testable import WegaMacUpdater

/// The counted texts of the AI Tools section: each row of the specification's two tables of forms.
@Suite("AI tools words")
struct AIToolsWordsTests {
    private static let polish: [(key: String, forms: [String])] = [
        ("%@ pluginów", ["1 plugin", "2 pluginy", "5 pluginów"]),
        ("%@ pluginów z nowszą wersją",
         ["1 plugin z nowszą wersją", "2 pluginy z nowszą wersją", "5 pluginów z nowszą wersją"]),
        ("%@ wymaga uwagi", ["1 wymaga uwagi", "2 wymagają uwagi", "5 wymaga uwagi"]),
        ("%@ innych należy do projektów, więc ich tu nie ma.", [
            "1 inny należy do projektu, więc go tu nie ma.",
            "2 inne należą do projektów, więc ich tu nie ma.",
            "5 innych należy do projektów, więc ich tu nie ma.",
        ]),
        ("%@ innych ma inny zakres, więc ich tu nie ma.", [
            "1 inny ma inny zakres, więc go tu nie ma.",
            "2 inne mają inny zakres, więc ich tu nie ma.",
            "5 innych ma inny zakres, więc ich tu nie ma.",
        ]),
        ("%@ innych należy do projektów, więc ich tu nie pokazuję.", [
            "1 inny należy do projektu, więc go tu nie pokazuję.",
            "2 inne należą do projektów, więc ich tu nie pokazuję.",
            "5 innych należy do projektów, więc ich tu nie pokazuję.",
        ]),
        ("%@ innych ma inny zakres, więc ich tu nie pokazuję.", [
            "1 inny ma inny zakres, więc go tu nie pokazuję.",
            "2 inne mają inny zakres, więc ich tu nie pokazuję.",
            "5 innych ma inny zakres, więc ich tu nie pokazuję.",
        ]),
        ("%@ pluginów Claude Code",
         ["1 plugin Claude Code", "2 pluginy Claude Code", "5 pluginów Claude Code"]),
        ("%@ dni temu", ["1 dzień temu", "2 dni temu", "5 dni temu"]),
    ]

    private static let english: [(key: String, forms: [String])] = [
        ("%@ pluginów", ["1 plugin", "2 plugins", "5 plugins"]),
        ("%@ pluginów z nowszą wersją",
         ["1 plugin with a newer version", "2 plugins with a newer version", "5 plugins with a newer version"]),
        ("%@ wymaga uwagi", ["1 needs attention", "2 need attention", "5 need attention"]),
        ("%@ innych należy do projektów, więc ich tu nie ma.", [
            "1 other belongs to a project, so it is not here.",
            "2 others belong to projects, so they are not here.",
            "5 others belong to projects, so they are not here.",
        ]),
        ("%@ innych ma inny zakres, więc ich tu nie ma.", [
            "1 other has a different scope, so it is not here.",
            "2 others have a different scope, so they are not here.",
            "5 others have a different scope, so they are not here.",
        ]),
        ("%@ innych należy do projektów, więc ich tu nie pokazuję.", [
            "1 other belongs to a project, so I don't show it here.",
            "2 others belong to projects, so I don't show them here.",
            "5 others belong to projects, so I don't show them here.",
        ]),
        ("%@ innych ma inny zakres, więc ich tu nie pokazuję.", [
            "1 other has a different scope, so I don't show it here.",
            "2 others have a different scope, so I don't show them here.",
            "5 others have a different scope, so I don't show them here.",
        ]),
        ("%@ pluginów Claude Code", ["1 Claude Code plugin", "2 Claude Code plugins", "5 Claude Code plugins"]),
        ("%@ dni temu", ["1 day ago", "2 days ago", "5 days ago"]),
    ]

    @Test("Every counted text has its Polish form for 1, 2 and 5")
    func polishForms() {
        withLanguage(.pl) {
            for row in Self.polish {
                #expect([1, 2, 5].map { trp(row.key, $0) } == row.forms)
            }
        }
    }

    @Test("Every counted text has its English form for 1, 2 and 5")
    func englishForms() {
        withLanguage(.en) {
            for row in Self.english {
                #expect([1, 2, 5].map { trp(row.key, $0) } == row.forms)
            }
            // The band's part has one Polish form for every number, so it is not counted.
            #expect([1, 2, 5].map { trf("%@ z nowszą wersją", "\($0)") }
                == ["1 with a newer version", "2 with a newer version", "5 with a newer version"])
        }
    }
}
