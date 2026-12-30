import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("AI tools models page")
struct AIToolsModelsSourceTests {
    private static let cloud = OllamaModel(name: "gpt-oss:120b-cloud", sizeInBytes: 384, digest: nil, kind: .cloudReference)
    private static let variant = OllamaModel(
        name: "helper:latest", sizeInBytes: 2_000_000_000, digest: "b", kind: .ownVariant(base: "llama3.2:3b"))
    private static let local = OllamaModel(
        name: "llama3.2:3b", sizeInBytes: 2_019_393_189, digest: "sha256:a80c4f17acd55265feec403c7aef86be0c25983ab279d83f",
        kind: .local)

    private static let failures: [OllamaModelListFailure] = [
        .addressNotLocal, .redirected, .timedOut, .answerTooLarge, .unexpectedStatus(503), .unreadableAnswer,
        .connectionFailed,
    ]

    private func page(_ models: [OllamaModel], unreadable: Int = 0, freeBytes: Int64? = nil) -> AIToolsSourcePage {
        AIToolsModelsText.page(.listed(models, unreadable: unreadable), freeBytes: freeBytes)
    }

    private func entries(_ page: AIToolsSourcePage) -> [AIToolsSourceEntry] {
        page.groups.flatMap(\.entries)
    }

    /// Everything a person can read on the page.
    private func words(_ page: AIToolsSourcePage) -> String {
        let entryWords = entries(page).flatMap { entry in
            [entry.name, entry.detail, entry.badge?.text, entry.version, entry.explanation].compactMap { $0 }
                + entry.rows.flatMap { [$0.label, $0.value] }
        }
        return ([page.summary] + page.notes + page.groups.compactMap(\.title) + entryWords).joined(separator: "\n")
    }

    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    @Test func modelShowsItsNameTagSizeAndShortDigest() throws {
        let entry = try #require(entries(page([Self.local])).first)

        #expect(entry.name == "llama3.2")
        #expect(entry.detail == "3b · \(size(2_019_393_189))")
        #expect(entry.badge?.text == "Model na tym Macu")
        #expect(entry.rows.map(\.value).contains("a80c4f17acd5"))
        #expect(page([Self.local]).summary == "1 model")
    }

    @Test func unknownSizeIsSaidAndNotGuessed() throws {
        let model = OllamaModel(name: "m:latest", sizeInBytes: nil, digest: nil, kind: .local)

        let entry = try #require(entries(page([model])).first)

        #expect(entry.detail == "latest · rozmiar nieznany")
        #expect(entry.rows.map(\.value).contains("Nie ustalono"))
    }

    @Test func onlyAModelThatCanBeDownloadedAgainOffersIt() {
        let listed = entries(page([Self.cloud, Self.variant, Self.local]))

        #expect(listed.map(\.badge?.text) == ["Model w chmurze", "Własny wariant", "Model na tym Macu"])
        #expect(listed.map(\.action) == [nil, nil, .change(.update(.model(name: "llama3.2:3b")))])
        #expect(listed.map(\.item) == [nil, nil, .model(name: "llama3.2:3b")])
        #expect(listed[0].explanation.contains("nie mam czego pobierać"))
        #expect(listed[1].explanation.contains("llama3.2:3b"))
        #expect(listed[1].explanation.contains("Nie pobieram go"))
    }

    @Test func whatTheButtonAsksAndWhatWegaNeverDoesIsSaidOnce() {
        let notes = page([Self.local, Self.local(named: "qwen3:8b")]).notes

        #expect(notes.filter { $0.contains("pytam rejestr Ollamy") }.count == 1)
        #expect(notes.filter { $0.contains("żadnego nie usuwam") }.count == 1)
        #expect(!notes.contains { $0.contains("później") })
    }

    @Test func cloudReferencesAndOwnVariantsAreNeverPromisedADownload() {
        let text = words(page([Self.cloud, Self.variant]))

        #expect(!text.contains("nowsza wersja"))
        #expect(!text.contains("Pobierz ponownie"))
    }

    @Test func freeSpaceIsSaidWithoutPresentingTheFolderAsCertain() throws {
        let note = try #require(page([Self.local], freeBytes: 5_000_000_000).notes.first { $0.contains("wolnego") })

        #expect(note.contains(size(5_000_000_000)))
        #expect(note.contains("może trzymać modele gdzie indziej"))
    }

    @Test(arguments: [nil, 0, -1] as [Int64?])
    func spaceThatCannotBeToldIsNotShownAsANumber(freeBytes: Int64?) {
        let notes = page([Self.local], freeBytes: freeBytes).notes

        #expect(notes.contains("Nie umiem powiedzieć, ile jest wolnego miejsca na modele."))
    }

    @Test func noModelsIsNotAnError() {
        let empty = page([])

        #expect(empty.summary == "0 modeli")
        #expect(empty.notes.first == "Ollama działa, ale nie ma jeszcze żadnego modelu.")
        #expect(empty.groups.isEmpty)
    }

    @Test func unreadableRowsNeverBecomeAClaimThatThereAreNoModels() {
        let text = words(page([], unreadable: 2))

        #expect(!text.contains("żadnego modelu"))
        #expect(!text.contains("0 modeli"))
        #expect(text.contains("2 pozycje"))
    }

    @Test func aStoppedServerIsCalmAndAdmitsItOnlyAskedOneAddress() {
        let stopped = AIToolsModelsText.page(.notRunning, freeBytes: 1)

        #expect(stopped.summary == "Ollama nie działa, a ja jej nie uruchamiam")
        #expect(stopped.notes.count == 1)
        #expect(stopped.notes.first?.contains("pod innym adresem") == true)
        #expect(stopped.groups.isEmpty)
    }

    @Test func everyFailureHasItsOwnWordsWithoutAnAddress() {
        for language in [AppLanguage.pl, .en] {
            withLanguage(language) {
                let pages = Self.failures.map { AIToolsModelsText.page(.failed($0), freeBytes: 1) }

                #expect(Set(pages.compactMap(\.notes.first)).count == Self.failures.count)
                for page in pages {
                    let text = words(page)
                    #expect(!page.summary.isEmpty)
                    #expect(!text.contains("127.0.0.1"))
                    #expect(!text.contains("11434"))
                    #expect(!text.contains("http"))
                    #expect(!text.contains("0 modeli"))
                }
            }
        }
    }

    @Test func aStoppedReadClaimsNothingAboutModels() {
        let stopped = AIToolsModelsText.page(nil, freeBytes: 1)

        #expect(stopped.summary == "Przerwałam czytanie listy modeli")
        #expect(stopped.groups.isEmpty)
    }

    @Test func registryAddressesAndPathsNeverReachThePage() {
        let remote = OllamaModel(
            name: "registry.example.invalid:5000/team/private:7b", sizeInBytes: 1, digest: nil, kind: .local)
        let fromFile = OllamaModel(
            name: "mine:latest", sizeInBytes: 1, digest: nil,
            kind: .ownVariant(base: "/Users/sample/.ollama/models/blobs/sha256-abc"))

        let shown = page([remote, fromFile])
        let text = words(shown)

        #expect(entries(shown).map(\.name) == ["mine", "team/private"])
        #expect(!text.contains("example.invalid"))
        #expect(!text.contains("/Users"))
        #expect(!text.contains("blobs"))
    }

    @Test func theSourceAsksTheServerAndTheVolumeOfTheModelsFolder() async {
        let folder = URL(fileURLWithPath: "/Volumes/Sample/models", isDirectory: true)
        let source = AIToolsModelsSource(
            lister: OllamaModelLister(transport: StubOllamaAnswer(body: #"{"models":[{"name":"m:1b","size":10}]}"#)),
            modelsFolder: folder,
            probe: { $0.path == folder.path ? 7_000_000_000 : nil })

        let page = await source.read().page()

        #expect(source.source == .models)
        #expect(entries(page).map(\.name) == ["m"])
        #expect(words(page).contains(size(7_000_000_000)))
    }

    private static func local(named name: String) -> OllamaModel {
        OllamaModel(name: name, sizeInBytes: 1, digest: nil, kind: .local)
    }
}

private struct StubOllamaAnswer: HTTPTransport {
    let body: String

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { throw URLError(.badURL) }
        return (Data(body.utf8), response)
    }
}
