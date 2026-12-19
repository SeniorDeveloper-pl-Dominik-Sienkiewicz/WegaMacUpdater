import Testing
import MacUpdaterCore
@testable import WegaMacUpdater

@Suite("Wega communication style") @MainActor
struct CompanionStyleTests {
    @Test func professionalCopyKeepsTheScanResultAndLocalizesIt() {
        for language in [AppLanguage.pl, .en] {
            withLanguage(language) {
                let news = tr("Hau! Nowe paczki?")
                #expect(CompanionStyle.friendly.line(news) == news)
                #expect(CompanionStyle.professional.line(news) == tr("Dostępne aktualizacje"))
                #expect(CompanionStyle.professional.line(tr("Wszystko pod kontrolą!")) == tr("Wszystko aktualne"))
                #expect(CompanionStyle.professional.readyTitle == tr("Sprawdź aktualizacje"))
                #expect(CompanionStyle.professional.emptyMessage != CompanionStyle.friendly.emptyMessage)
                for count in [1, 2, 5, 12, 22] {
                    let friendly = trp("Gotowe! %@ pakietów odświeżonych.", count)
                    let short = trp("Zaktualizowano %@ pakietów", count)
                    #expect(CompanionStyle.professional.line(friendly, professional: short) == short)
                    #expect(CompanionStyle.friendly.line(friendly, professional: short) == friendly)
                }
            }
        }
    }

    @Test func professionalScansStillIdentifyEachSource() {
        for language in [AppLanguage.pl, .en] {
            withLanguage(language) {
                for (caption, source) in [(tr("Wega węszy po Homebrew…"), "Homebrew"),
                                          (tr("Wega węszy w App Store…"), "App Store"),
                                          (tr("Wega węszy w npm…"), "npm")] {
                    let result = CompanionStyle.professional.line(caption)
                    #expect(result != caption)
                    #expect(result.contains(source))
                    #expect(CompanionStyle.friendly.line(caption) == caption)
                }
                let vendor = tr("Wega węszy u producentów…")
                #expect(CompanionStyle.professional.line(vendor) != vendor)
            }
        }
    }

    @Test func safetyAndUnrecognizedMessagesAreNeverShortened() {
        for language in [AppLanguage.pl, .en] {
            withLanguage(language) {
                let messages = [tr("Zmienił się podpis producenta"), tr("Część źródeł milczy — nie wiem, czy to wszystko."),
                                tr("Wybierz aplikacje do odinstalowania."), trp("Notatki %@ wydań wspominają o bezpieczeństwie.", 2),
                                "password requested", "failure: " + tr("Hau! Nowe paczki?")]
                for message in messages {
                    #expect(CompanionStyle.friendly.line(message) == message)
                    #expect(CompanionStyle.professional.line(message) == message)
                }
            }
        }
    }
}
