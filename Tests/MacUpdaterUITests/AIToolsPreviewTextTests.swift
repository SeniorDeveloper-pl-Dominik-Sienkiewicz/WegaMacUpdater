import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

/// The author's words and the changed lines in the preview: they come from other people, and a
/// missing or cut text read as "nothing changes" would be a wrong consent.
@Suite("AI tools preview texts") @MainActor
struct AIToolsPreviewTextTests {
    private typealias Samples = AIToolsUpdateSamples
    private typealias Words = AIToolsPreviewTextWords

    private static let text = AIToolsPreviewText(
        release: .described("Fixes.", isCut: false),
        files: [AIToolsFileText(name: "hooks/run.sh", kind: .changed, content: .lines([.init(.added, "echo")], isCut: false))],
        isComplete: true
    )

    @Test func theTextIsReadOnlyWhenAPartIsOpenedAndOnce() async throws {
        let plan = Samples.plan("formatter"), other = Samples.plan("linter")
        let screen = Screen([plan, other])
        await screen.preview([plan, other])
        #expect(await screen.reader.reads == [])

        screen.store.show(.author, of: plan, isOpen: true)
        screen.store.show(.files, of: plan, isOpen: true)
        #expect(screen.store.texts[plan.identity] == .reading)
        await screen.answer(Self.text, for: plan)

        #expect(await screen.reader.reads == [plan.identity])
        #expect(screen.store.texts == [plan.identity: .read(Self.text)])
        #expect(screen.store.isOpen(.files, of: plan.identity))
        #expect(!screen.store.isOpen(.files, of: other.identity))
    }

    @Test func nothingIsReadForAPlanThatIsNotShown() async throws {
        let shown = Samples.plan(candidate: .version("1.11.0"))
        let screen = Screen([shown])
        await screen.preview([shown])

        screen.store.show(.author, of: Samples.plan(candidate: .version("1.10.0")), isOpen: true)

        #expect(screen.store.texts.isEmpty)
        #expect(screen.store.textReads.isEmpty)
    }

    @Test func closingDropsTheTextAndALateAnswerIsIgnored() async throws {
        let plan = Samples.plan()
        let screen = Screen([plan])
        await screen.preview([plan])
        screen.store.show(.author, of: plan, isOpen: true)
        let read = try #require(screen.store.textReads[plan.identity])

        screen.store.close()
        #expect(screen.store.texts.isEmpty)
        await screen.reader.answer(Self.text, for: plan.identity)
        await read.value
        #expect(screen.store.texts.isEmpty)

        await screen.preview([plan])
        #expect(screen.store.texts.isEmpty)
        #expect(!screen.store.isOpen(.author, of: plan.identity))
    }

    @Test func aLateAnswerDoesNotEnterTheNextPreview() async throws {
        let plan = Samples.plan()
        let screen = Screen([plan])
        await screen.preview([plan])
        screen.store.show(.author, of: plan, isOpen: true)
        let first = try #require(screen.store.textReads[plan.identity])
        screen.store.close()
        await screen.preview([plan])
        screen.store.show(.author, of: plan, isOpen: true)

        await screen.reader.answer(Self.text, for: plan.identity)
        await first.value

        #expect(screen.store.texts[plan.identity] == .reading)
        await screen.answer(nil, for: plan)
        #expect(screen.store.texts[plan.identity] == .unavailable)
    }

    @Test func confirmingDropsTheTextAndAMissingTextChangesNothingToAgreeTo() async throws {
        let plan = Samples.plan(changes: [Samples.newHook])
        let screen = Screen([plan])
        await screen.preview([plan])
        let before = screen.store.phase
        screen.store.show(.files, of: plan, isOpen: true)
        await screen.answer(nil, for: plan)

        #expect(screen.store.phase == before)
        screen.store.set(.hooks, for: plan, given: true)
        #expect(screen.store.texts[plan.identity] == .unavailable, "a consent keeps the text")
        screen.store.confirm()
        #expect(screen.store.texts.isEmpty)
        await screen.store.work?.value
        #expect(screen.queue.calls.map(\.plans) == [[plan]])
    }

    @Test func turningTheSectionOffClosesThePreviewSoNothingMoreIsRead() async {
        let plan = Samples.plan()
        let screen = Screen([plan])
        await screen.preview([plan])

        screen.store.sectionSwitchedOff()
        screen.store.show(.author, of: plan, isOpen: true)

        #expect(screen.store.phase == .idle)
        #expect(screen.store.textReads.isEmpty)
    }

    @Test func turningTheSectionOffLeavesAResultOnScreen() async {
        let plan = Samples.plan()
        let screen = Screen([plan])
        await screen.preview([plan])
        screen.store.confirm()
        await screen.store.work?.value
        let ended = screen.store.phase

        screen.store.sectionSwitchedOff()

        #expect(ended != .idle)
        #expect(screen.store.phase == ended)
    }

    @Test(arguments: [AppLanguage.pl, .en])
    func everyGapHasItsOwnHonestSentence(_ language: AppLanguage) {
        withLanguage(language) {
            let empty = AIToolsPreviewText(release: .notDescribed, files: [], isComplete: true)
            let unread = AIToolsPreviewText(release: .unreadable, files: [], isComplete: false)
            let cut = AIToolsPreviewText(release: .described("a", isCut: true), files: Self.text.files, isComplete: false)
            let groups: [[String]] = [
                Words.authorNotes(.unavailable), Words.authorNotes(.read(empty)), Words.authorNotes(.read(unread)),
                Words.authorNotes(.read(cut)), Words.fileNotes(.unavailable), Words.fileNotes(.read(empty)),
                Words.fileNotes(.read(unread)), Words.fileNotes(.read(cut)),
                [Words.note(.notText) ?? ""], [Words.note(.tooLarge) ?? ""], [Words.note(.lines([], isCut: true)) ?? ""],
                [Words.note(.lines([], isCut: false)) ?? ""], [Words.note(.withheld) ?? ""],
            ]
            let sentences = groups.map { $0.joined(separator: " ") }
            #expect(sentences.allSatisfy { !$0.isEmpty })
            #expect(Set(sentences).count == sentences.count)
        }
    }

    @Test func anIncompleteListNeverReadsAsNoChanges() {
        withLanguage(.pl) {
            let noChanges = "Nie widzę zmian w treści plików."
            #expect(Words.fileNotes(.read(.init(release: .notDescribed, files: [], isComplete: true))) == [noChanges])
            let missing = Words.fileNotes(.read(.init(release: .notDescribed, files: [], isComplete: false)))
            #expect(!missing.contains(noChanges))
            #expect(missing.first?.hasPrefix("To nie wszystko") == true)
            #expect(Words.fileNotes(.read(Self.text)).isEmpty)
            #expect(Words.note(.lines([.init(.added, "a")], isCut: false)) == nil)
        }
    }

    @Test func whatIsMissingFromTheAuthorsWordsIsSaid() {
        func notes(_ release: AIToolsReleaseText) -> [String] {
            Words.authorNotes(.read(.init(release: release, files: [], isComplete: true)))
        }
        withLanguage(.pl) {
            #expect(notes(.notDescribed) == [
                "Nie znalazłam u autora opisu wydań między Twoją wersją a nową. To nie znaczy, że nic się nie zmienia.",
            ])
            #expect(notes(.unreadable) == [
                "Nie udało mi się odczytać słów autora, więc nie wiem, co pisze o tej aktualizacji.",
            ])
            #expect(notes(.described("a", isCut: true, gaps: [.unclearText, .offeredVersion])) == [
                "To słowa autora, nie moje. Nie sprawdzam, czy są prawdziwe.",
                "Nie znalazłam u autora opisu samej nowej wersji. Pokazuję tylko wydania przed nią.",
                "Autor napisał coś jeszcze, ale nie wiem, którego wydania to dotyczy, więc tego nie pokazuję.",
                "To nie cały opis autora. Jego koniec się nie zmieścił.",
            ])
        }
    }

    @Test func theAuthorsWordsAreMarkedAsTheAuthorsAndShownAsTyped() {
        withLanguage(.pl) {
            let text = AIToolsPreviewText(
                release: .described("**Fixes** [here](https://example.com)\r\n\tmore\u{202E}", isCut: false),
                files: [], isComplete: true
            )
            #expect(Words.authorNotes(.read(text)) == ["To słowa autora, nie moje. Nie sprawdzam, czy są prawdziwe."])
            #expect(Words.authorText(.read(text)) == "**Fixes** [here](https://example.com)\n    more⟨U+202E⟩")
            #expect(Words.authorText(.unavailable) == nil)
        }
    }

    @Test(arguments: ["\u{202E}", "\u{202D}", "\u{2066}", "\u{200B}", "\u{2060}", "\u{FEFF}", "\u{00AD}", "\u{3164}",
                      "\u{115F}", "\u{034F}", "\u{E0041}", "\u{E0100}", "\u{2028}", "\u{0007}", "\u{001B}", "\r", "\n", "\u{E000}",
                      "\u{00A0}", "\u{2003}", "\u{3000}", "\u{2800}", "\u{FE0F}"])
    func aHiddenCharacterIsMadeVisible(_ hidden: String) throws {
        let code = String(try #require(hidden.unicodeScalars.first).value, radix: 16, uppercase: true)
        let padded = String(repeating: "0", count: max(0, 4 - code.count)) + code
        #expect(AIToolsUpdateText.visible("a\(hidden)b") == "a⟨U+\(padded)⟩b")
    }

    @Test func aLineKeepsItsIndentAndEverythingThatCanBeSeen() {
        let line = "    if a < 1 { echo \"zażółć ⚠️ \(String(repeating: "x", count: 200))\" }"
        #expect(AIToolsUpdateText.visible(line) == line)
        #expect(AIToolsUpdateText.visible("\tx") == "    x")
    }

    @Test func addedAndRemovedLinesDifferByASignAndInWordsNotOnlyByColour() {
        withLanguage(.pl) {
            let lines: [AIToolsTextLine] = [.init(.added, "echo x"), .init(.removed, "echo x"), .init(.same, "echo x"), .init(.gap, "")]
            #expect(lines.map(Words.sign) == ["+", "−", " ", "⋯"])
            #expect(lines.map(Words.spoken) == [
                "Dodana linia: echo x", "Usunięta linia: echo x", "echo x", "Pominięte niezmienione linie",
            ])
        }
    }

    @Test func marksAreExplainedInWordsOnlyWhereTheyStand() {
        withLanguage(.pl) {
            func file(_ lines: [AIToolsTextLine]) -> AIToolsFileText {
                AIToolsFileText(name: "f", kind: .changed, content: .lines(lines, isCut: false))
            }
            let plain = Words.legends([file([.init(.added, "a␍⊘[secret]")])])
            let marked = Words.legends([
                file([.init(.added, "a␍", marks: [.carriageReturn])]),
                file([.init(.added, "b⊘", marks: [.missingNewline]), .init(.added, "[secret]", marks: [.masked])]),
                file([.init(.added, "c…", marks: [.cut])]),
            ])
            #expect(Array(marked.prefix(plain.count)) == plain)
            let added = marked.dropFirst(plain.count)
            #expect(added.count == 4)
            for (sentence, mark) in zip(added, ["␍", "⊘", "[secret]", "…"]) { #expect(sentence.contains(mark)) }
        }
    }

    @Test func aMarkIsSpokenInWordsAndTheSameCharacterOfTheFileIsNot() {
        withLanguage(.pl) {
            #expect(Words.spoken(.init(.added, "a␍", marks: [.carriageReturn])) == "Dodana linia: a (na końcu znak CR)")
            #expect(Words.spoken(.init(.removed, "a⊘", marks: [.missingNewline])) == "Usunięta linia: a (bez znaku końca linii)")
            #expect(Words.spoken(.init(.added, "…a…␍", marks: [.cut, .carriageReturn]))
                == "Dodana linia: …a… (tylko część długiej linii) (na końcu znak CR)")
            #expect(Words.spoken(.init(.added, "a␍")) == "Dodana linia: a␍")
        }
    }

    @Test func aFileNotComparedToTheEndSaysThatKeptLinesMayStandInIt() {
        func file(_ mayShowKeptLines: Bool) -> AIToolsFileText {
            AIToolsFileText(name: "f", kind: .changed, content: .notText, mayShowKeptLines: mayShowKeptLines)
        }
        #expect(Words.keptLinesNote(file(true))?.isEmpty == false)
        #expect(Words.keptLinesNote(file(false)) == nil)
    }

    /// The store over doubles, with a reader that answers when the test says.
    @MainActor
    private final class Screen {
        let reader: Reader
        let queue: FakeAIToolsUpdateQueue
        let store: AIToolsUpdateStore

        init(_ plans: [AIToolsOperationPlan]) {
            let planning = FakeAIToolsPlanning(plans: Dictionary(uniqueKeysWithValues: plans.map { ($0.identity, $0) }))
            let reader = Reader(), queue = FakeAIToolsUpdateQueue()
            var dependencies = AIToolsUpdateStore.Dependencies(
                planning: planning,
                admission: AIToolsAdmissionRule { await planning.facts(for: $0) },
                queue: queue,
                readPluginsAgain: {}
            )
            dependencies.readText = { await reader.read($0.identity) }
            self.reader = reader
            self.queue = queue
            store = AIToolsUpdateStore(dependencies)
        }

        func preview(_ plans: [AIToolsOperationPlan]) async {
            store.prepare(plans.map(\.identity))
            await store.work?.value
        }

        func answer(_ text: AIToolsPreviewText?, for plan: AIToolsOperationPlan) async {
            let read = store.textReads[plan.identity]
            await reader.answer(text, for: plan.identity)
            await read?.value
        }
    }

    /// Holds each read, also a cancelled one, until the test answers it.
    private actor Reader {
        private(set) var reads: [AIToolsPluginIdentity] = []
        private var waiting: [AIToolsPluginIdentity: [CheckedContinuation<AIToolsPreviewText?, Never>]] = [:]
        private var early: [AIToolsPluginIdentity: [AIToolsPreviewText?]] = [:]

        func read(_ plugin: AIToolsPluginIdentity) async -> AIToolsPreviewText? {
            reads.append(plugin)
            if var answers = early[plugin], !answers.isEmpty {
                let answer = answers.removeFirst()
                early[plugin] = answers
                return answer
            }
            return await withCheckedContinuation { waiting[plugin, default: []].append($0) }
        }

        /// The oldest read gets it, or the next one if none waits.
        func answer(_ text: AIToolsPreviewText?, for plugin: AIToolsPluginIdentity) {
            if var readers = waiting[plugin], !readers.isEmpty {
                readers.removeFirst().resume(returning: text)
                waiting[plugin] = readers
            } else {
                early[plugin, default: []].append(text)
            }
        }
    }
}
