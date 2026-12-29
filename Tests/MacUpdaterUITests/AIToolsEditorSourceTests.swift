import Testing
@testable import MacUpdaterCore
@testable import WegaMacUpdater

@Suite("The page of editor extensions")
struct AIToolsEditorSourceTests {
    @Test func oneExtensionInTwoProfilesAndTwoEditorsHasAnEntryForEach() {
        let page = AIToolsEditorText.page([
            report(.vsCode, [found(.vsCode), found(.vsCode, profile: "b7")], profiles: ["b7"]),
            report(.cursor, [found(.cursor, block: .productUnconfirmed)]),
        ])

        let entries = page.groups.flatMap(\.entries)
        #expect(entries.count == 3)
        #expect(Set(entries.map(\.id)).count == 3)
        #expect(page.groups.map(\.title) == ["VS Code", "Cursor (produkt niepotwierdzony)"])
        #expect(entries.allSatisfy { $0.action == nil && $0.badge == nil })
        #expect(entries.allSatisfy { $0.explanation.hasPrefix("Rozszerzenia aktualizuje sam edytor.") })
        #expect(page.summary == "3 rozszerzenia")
    }

    @Test func profilesAreNumberedInTheEditorsOrderAndTheirNamesAreNeverShown() {
        let page = AIToolsEditorText.page([
            report(.vsCode, [found(.vsCode, profile: "a1"), found(.vsCode, profile: "z9"), found(.vsCode)],
                   profiles: ["z9", "a1"]),
        ])

        let entries = page.groups.flatMap(\.entries)
        #expect(entries.map(\.detail) == ["acme · profil domyślny", "acme · profil 1", "acme · profil 2"])
        #expect(entries.map(\.item) == [nil, "z9", "a1"].map {
            AIToolsItem.editorExtension(id: "acme.tool", editor: .vsCode, profile: $0)
        })
        let texts = [page.summary] + page.notes + entries.flatMap { entry in
            [entry.name, entry.detail ?? "", entry.explanation] + entry.rows.map(\.value)
        }
        #expect(!texts.contains { $0.contains("Secret client") })
    }

    @Test(arguments: [EditorExtensionOutcome.failed(.noPermission), .failed(.damagedData), .notFound])
    func oneEditorsFailureLeavesTheOthersEntries(outcome: EditorExtensionOutcome) {
        let page = AIToolsEditorText.page([
            report(.vsCode, [found(.vsCode)]),
            EditorExtensionReport(editor: .cursor, outcome: outcome),
        ])

        #expect(page.groups.map(\.id) == ["vs-code"])
        #expect(page.summary == "1 rozszerzenie")
        #expect(page.notes.filter { $0.hasPrefix("Cursor:") }.count == 1)
    }

    @Test func noEditorAtAllIsAQuietLine() {
        let page = AIToolsEditorText.page([
            EditorExtensionReport(editor: .vsCode, outcome: .notFound),
            EditorExtensionReport(editor: .cursor, outcome: .notFound),
        ])

        #expect(page.summary == "Nie znalazłam VS Code ani Cursora")
        #expect(page.groups.isEmpty)
        #expect(page.notes.isEmpty)
    }

    @Test func whatIsLeftOutIsSaid() {
        let list = EditorExtensionList(
            extensions: [],
            profiles: [
                EditorExtensionProfile(id: "a1", name: "Secret client", list: .sharesDefault),
                EditorExtensionProfile(id: "b2", name: "Secret client", list: .unreadable(.damagedData)),
            ],
            areProfilesReadable: true,
            unreadableEntryCount: 2,
            hasRemoteWindows: true
        )

        let page = AIToolsEditorText.page([EditorExtensionReport(editor: .vsCode, outcome: .read(list))])

        #expect(page.notes == [
            "VS Code, profil 1: używa rozszerzeń profilu domyślnego.",
            "VS Code, profil 2: nie umiem odczytać listy rozszerzeń tego profilu.",
            "VS Code: nie umiem odczytać części wpisów: 2 pozycje.",
            "VS Code: rozszerzeń z okien zdalnych tu nie ma, bo są po drugiej stronie.",
        ])
    }

    private func found(
        _ editor: AIToolsAgent, profile: String? = nil, block: EditorExtensionChangeBlock? = nil
    ) -> EditorExtension {
        EditorExtension(publisher: "acme", name: "tool", version: "1.0.0", editor: editor,
                        profile: profile, changeBlock: block)
    }

    private func report(
        _ editor: AIToolsAgent, _ extensions: [EditorExtension], profiles: [String] = []
    ) -> EditorExtensionReport {
        EditorExtensionReport(editor: editor, outcome: .read(EditorExtensionList(
            extensions: extensions,
            profiles: profiles.map { EditorExtensionProfile(id: $0, name: "Secret client", list: .own) },
            areProfilesReadable: true,
            unreadableEntryCount: 0,
            hasRemoteWindows: false
        )))
    }
}
