import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Command palette")
@MainActor
struct CommandPaletteTests {
    @Test(arguments: [AppLanguage.pl, .en])
    func eitherLanguageFindsTheSameReview(_ language: AppLanguage) {
        LocalizedStrings.withScopedLanguage(language) {
            #expect(PaletteCommand.matches("  STAN zrodel ") == [.show(.sources)])
            #expect(PaletteCommand.matches("Source status") == [.show(.sources)])
            #expect(PaletteCommand.matches("undo updates") == [.show(.rollback)])
            #expect(PaletteCommand.matches("duplikaty") == [.duplicates])
            #expect(PaletteCommand.matches("needs attention") == [.show(.updates(.attention))])
            #expect(PaletteCommand.matches("skan") == [.scan])
        }
    }

    @Test func queryChangesNeverSubmitAnOldChoice() {
        var cursor = PaletteCursor()
        cursor.move(by: -1)
        #expect(cursor.selected == cursor.results.last)
        cursor.move(by: 1)
        #expect(cursor.selected == cursor.results.first)
        cursor.query = "xyz123"
        cursor.move(by: 1)
        #expect(cursor.selected == nil)
        cursor.query = "reguly"
        #expect(cursor.selected == .show(.rules))
    }

    /// „Narzędzia AI” can be hidden. The first list, before any input, follows that as well.
    @Test(arguments: [AppLanguage.pl, .en])
    func aHiddenSectionIsNeitherListedNorFound(_ language: AppLanguage) {
        LocalizedStrings.withScopedLanguage(language) {
            #expect(PaletteCommand.matches("AI Tools", aiToolsVisible: true) == [.show(.aiTools)])
            #expect(PaletteCommand.matches("AI Tools", aiToolsVisible: false).isEmpty)
            let everything = PaletteCursor(aiToolsVisible: true).results
            #expect(everything.contains(.show(.aiTools)))
            #expect(PaletteCursor(aiToolsVisible: false).results == everything.filter { $0 != .show(.aiTools) })
        }
    }

    @Test func pendingReviewAndBusyCleanupBlockOnlyTheAffectedCommands() {
        let blocked = PaletteAvailability(canStartCheck: true, reviewPending: true, cleanupIdle: false)
        #expect(!blocked.allows(.scan))
        #expect(!blocked.allows(.duplicates))
        #expect(blocked.allows(.show(.rollback)))
        let scanning = PaletteAvailability(canStartCheck: false, reviewPending: false, cleanupIdle: true)
        #expect(!scanning.allows(.scan))
        #expect(scanning.allows(.duplicates))
        #expect(PaletteAvailability(canStartCheck: true, reviewPending: false, cleanupIdle: true).allows(.scan))
    }
}
