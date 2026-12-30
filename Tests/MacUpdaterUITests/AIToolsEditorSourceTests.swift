import Foundation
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
        #expect(entries.map(\.action) == [
            .openInEditor(.vsCode, extensionID: "acme.tool"),
            .openInEditor(.vsCode, extensionID: "acme.tool"),
            nil,
        ])
        #expect(entries.allSatisfy { $0.badge == nil })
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

    @Test func theAddressIsTheDocumentedOneOfVSCode() {
        let address = AIToolsEditorOpener.address(.vsCode, extensionID: "ms-python.Python2")

        #expect(address?.absoluteString == "vscode:extension/ms-python.Python2")
    }

    @Test(arguments: [
        "", "acme", "acme.", ".tool", "acme.tool.more", "-acme.tool", "acme.-tool", "acme.to_ol", "acme.to ol",
        "acme.tool\n", "acme.tool/../x", "acme.tool?install=1", "acme.tool#x", "acme.%2e", "acmé.tool",
        "acme.tool\u{301}",
    ])
    func anIdentifierThatIsNotAPublisherAndANameGivesNoAddress(identifier: String) {
        #expect(AIToolsEditorOpener.address(.vsCode, extensionID: identifier) == nil)
    }

    @Test(arguments: AIToolsAgent.allCases.filter { $0 != .vsCode })
    func noOtherEditorHasAnAddress(editor: AIToolsAgent) {
        #expect(AIToolsEditorOpener.address(editor, extensionID: "acme.tool") == nil)
    }

    @Test func theButtonNamesTheEditorAndOnlyAUsableAddressHasOne() {
        withLanguage(.pl) {
            #expect(AIToolsSourceText.buttonTitle(.openInEditor(.vsCode, extensionID: "acme.tool"))
                == "Otwórz w VS Code")
        }
        #expect(AIToolsSourceText.buttonTitle(.openInEditor(.cursor, extensionID: "acme.tool")) == nil)
        #expect(AIToolsSourceText.buttonTitle(.openInEditor(.vsCode, extensionID: "acme")) == nil)
    }

    @Test func anEntryWithoutAButtonSaysWhyAndAnotherProfileIsSaid() {
        let page = AIToolsEditorText.page([
            report(.vsCode, [found(.vsCode), found(.vsCode, profile: "b7"), found(.vsCode, name: "od_d")],
                   profiles: ["b7"]),
            report(.cursor, [found(.cursor)]),
        ])

        let entries = page.groups.flatMap(\.entries)
        let told = ["bieżącym profilu", "nietypowy zapis", "nie ma tu przycisku"]
            .map { sentence in entries.map { $0.explanation.contains(sentence) } }
        #expect(entries.map { $0.action != nil } == [false, true, true, false])
        #expect(told == [
            [false, false, true, false],
            [true, false, false, false],
            [false, false, false, true],
        ])
    }

    @Test func thePressHandsTheAddressToTheSystem() {
        let spy = SpyOpener()

        let reason = AIToolsEditorOpener(opener: spy).open(.vsCode, extensionID: "acme.tool")

        #expect(reason == nil)
        #expect(spy.opened.map(\.absoluteString) == ["vscode:extension/acme.tool"])
        #expect(AIToolsEditorOpener(opener: spy)
            .missingEditorReason(for: .openInEditor(.vsCode, extensionID: "acme.tool")) == nil)
    }

    @Test func aMissingEditorIsSaidAndNothingIsOpened() {
        let spy = SpyOpener(handles: false)
        let editors = AIToolsEditorOpener(opener: spy)

        withLanguage(.pl) {
            let sentence = "Nie znalazłam VS Code na tym Macu, więc nie mam gdzie tego otworzyć."
            #expect(editors.missingEditorReason(for: .openInEditor(.vsCode, extensionID: "acme.tool")) == sentence)
            #expect(editors.open(.vsCode, extensionID: "acme.tool") == sentence)
        }
        #expect(spy.opened.isEmpty)
    }

    @Test func aRefusalOfTheSystemIsSaid() {
        let editors = AIToolsEditorOpener(opener: SpyOpener(accepts: false))

        withLanguage(.pl) {
            #expect(editors.open(.vsCode, extensionID: "acme.tool") == "Nie udało mi się otworzyć VS Code.")
        }
    }

    @Test func onlyARefusalOfTheSystemStaysUnderTheButtonUntilTheChoiceChanges() {
        let action = AIToolsSourceAction.openInEditor(.vsCode, extensionID: "acme.tool")
        let other = AIToolsSourceAction.openInEditor(.vsCode, extensionID: "acme.other")
        var refusal = AIToolsEditorRefusal()

        withLanguage(.pl) {
            let missing = refusal.press(action, with: AIToolsEditorOpener(opener: SpyOpener(handles: false)))
            #expect(missing != nil)
            #expect(refusal.reason(for: action) == nil, "VS Code may be installed by the next draw")

            let refused = refusal.press(action, with: AIToolsEditorOpener(opener: SpyOpener(accepts: false)))
            #expect(refused != nil)
            #expect(refusal.reason(for: action) == "Nie udało mi się otworzyć VS Code.")
            #expect(refusal.reason(for: other) == nil)
        }
        refusal.clear()
        #expect(refusal.reason(for: action) == nil)
    }

    private final class SpyOpener: URLOpening, @unchecked Sendable {
        private let handles: Bool
        private let accepts: Bool
        private(set) var opened: [URL] = []

        init(handles: Bool = true, accepts: Bool = true) {
            self.handles = handles
            self.accepts = accepts
        }

        func canOpen(_ url: URL) -> Bool { handles }

        func open(_ url: URL) -> Bool {
            opened.append(url)
            return handles && accepts
        }
    }

    private func found(
        _ editor: AIToolsAgent, name: String = "tool", profile: String? = nil,
        block: EditorExtensionChangeBlock? = nil
    ) -> EditorExtension {
        EditorExtension(publisher: "acme", name: name, version: "1.0.0", editor: editor,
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
