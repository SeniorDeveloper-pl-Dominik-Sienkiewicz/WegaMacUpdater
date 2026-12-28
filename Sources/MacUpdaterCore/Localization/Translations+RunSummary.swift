import Foundation

extension Translations {
    /// C2 stage 4 — the after-update summary: the notes of its rows, the band's check and its
    /// summary, and the list's summary header and groups ("Nie udało się: %@", "Pokaż log",
    /// "Cofnij" and "Zaufaj nowemu podpisowi" already exist elsewhere and are reused).
    static let runSummary: [String: String] = [
        "kopia do %@": "backup until %@",
        "bez cofnięcia": "no undo",
        "cofnięto do %@": "undone to %@",
        "nie udało się — szczegóły w logu": "failed — details in the log",
        "nadal nieaktualna po sprawdzeniu": "still outdated after the check",
        "nowa wersja nie przeszła kontroli — przywróciłam poprzednią": "the new version failed its check — I restored the previous one",
        "zainstalowano, ale sprawdzenie nie potwierdziło wyniku": "installed, but the check could not confirm it",
        "Dokończ aktualizację w App Store": "Finish updating in the App Store",
        "Rozszerzenie Safari zaktualizuj w App Store.": "Update this Safari extension in the App Store.",
        "zatrzymano przed startem": "stopped before it started",
        "pominęłam: ten macOS nie pozwala narzędziu mas instalować z App Store — zaktualizuj aplikację w App Store":
            "skipped: this macOS doesn't let mas install from the App Store — update the app in the App Store",
        "nie uruchomiłam — szczegóły w logu": "not started — details in the log",
        "Sprawdzam wynik · %@": "Checking the result · %@",
        "Odświeżam listę…": "Refreshing the list…",
        "Wynik pokażę po sprawdzeniu.": "I'll show the result after the check.",
        "Zaktualizowano %@ z %@": "Updated %@ of %@",
        "Zaktualizowano: %@": "Updated: %@",
        "Cofnięto: %@": "Rolled back: %@",
        "Bez potwierdzenia: %@": "Not confirmed: %@",
        "Nie zaczęłam: %@": "Not started: %@",
        "U producenta": "With the developer",
        "U producenta: %@": "With the developer: %@",
        "Pokaż podsumowanie": "Show summary",
        "Zamknij podsumowanie": "Close summary",
        "Wynik aktualizacji": "Update result",
        "Wymaga uwagi": "Needs attention",
        "Nie zaczęłam": "Not started",
        "Do dokończenia u producenta": "To finish with the developer",
        "Zaktualizowano": "Updated",
        "Pozostałe aktualizacje: %@ ›": "Remaining updates: %@ ›",
        "cofam…": "undoing…",
    ]
}
