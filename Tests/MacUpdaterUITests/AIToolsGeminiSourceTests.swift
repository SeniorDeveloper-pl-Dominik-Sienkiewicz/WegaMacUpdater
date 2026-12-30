import Testing
@testable import MacUpdaterCore
@testable import WegaMacUpdater

@Suite("The page of Gemini CLI extensions")
struct AIToolsGeminiSourceTests {
    @Test func aRemoteInstallIsSentToGeminiCLIAndNothingOffersAnUpdate() {
        let installs: [GeminiExtensionInstall] = [.git, .release, .localCopy, .link, .unknown]
        let outcome = read(installs.enumerated().map { found("e\($0.offset)", install: $0.element) })

        let entries = AIToolsGeminiText.page(outcome).groups.flatMap(\.entries)

        #expect(entries.map(\.item) == [.geminiExtension(name: "e0"), .geminiExtension(name: "e1"), nil, nil, nil])
        #expect(entries.allSatisfy { $0.action == nil && $0.badge == nil })
        let consent = "Gemini CLI pyta przy aktualizacji o zgodę, a ja nie odpowiadam za Ciebie. "
            + "Zaktualizuj to rozszerzenie w Gemini CLI."
        #expect(entries.map { $0.explanation == consent } == [true, true, false, false, false])
        #expect(entries.map { $0.rows.last?.value.hasPrefix("gemini extensions update ") == true }
            == [true, true, false, false, false])
        #expect(entries.first?.rows.last?.value == "gemini extensions update e0")
        #expect(entries[3].explanation.contains("nie ma czego aktualizować"))
    }

    @Test func aNameACommandWouldReadAsAnOptionIsNotPutInACommand() {
        let entry = AIToolsGeminiText.page(read([found("-all", install: .git)])).groups.first?.entries.first

        #expect(entry?.item == nil)
        #expect(entry?.rows.contains { $0.value.contains("gemini extensions") } == false)
    }

    @Test func whatCannotBeToldIsNotShownAsZeroOrAsOn() {
        let contents = GeminiExtensionContents(mcpServers: nil, commands: 2, contextFiles: 0, hooks: nil, skills: 1)
        let page = AIToolsGeminiText.page(read([found("tool", enabled: nil, contents: contents)]))

        let rows = page.groups.first?.entries.first?.rows.map(\.value)
        #expect(rows == ["1.0.0", "Nie ustalono", "Nie ustalono", "Nie ustalono", "2", "0", "Nie ustalono", "1"])
    }

    @Test func theProgramIsNeverClaimedToBeInstalled() {
        let page = AIToolsGeminiText.page(.read(GeminiExtensionList(extensions: [found("tool")], unreadableCount: 2)))

        #expect(page.summary == "1 rozszerzenie")
        #expect(page.notes == [
            "Czytam tylko pliki rozszerzeń i nie uruchamiam Gemini CLI, więc nie wiem, czy sam program jest na tym Macu.",
            "Nie umiem odczytać części rozszerzeń: 2 pozycje.",
        ])
    }

    @Test func noFolderIsAQuietLine() {
        let page = AIToolsGeminiText.page(.notFound)

        #expect(page.summary == "Nie znalazłam rozszerzeń Gemini CLI")
        #expect(page.notes.isEmpty)
        #expect(page.groups.isEmpty)
    }

    @Test(arguments: [AIToolsCheckFailure.noPermission, .damagedData])
    func aFailedReadSaysSo(failure: AIToolsCheckFailure) {
        let page = AIToolsGeminiText.page(.failed(failure))

        #expect(page.groups.isEmpty)
        #expect(page.summary.hasPrefix("Nie "))
        #expect(page.notes.count == 1)
    }

    private func read(_ extensions: [GeminiExtension]) -> GeminiExtensionOutcome {
        .read(GeminiExtensionList(extensions: extensions, unreadableCount: 0))
    }

    private func found(
        _ name: String, install: GeminiExtensionInstall = .unknown, enabled: Bool? = true,
        contents: GeminiExtensionContents = GeminiExtensionContents(
            mcpServers: 0, commands: 0, contextFiles: 0, hooks: 0, skills: 0
        )
    ) -> GeminiExtension {
        GeminiExtension(name: name, version: "1.0.0", install: install, isEnabled: enabled, contents: contents)
    }
}
