import Foundation

/// English for the AI Tools section: agent commands.
extension Translations {
    static let aiToolsCLI: [String: String] = [
        "Nie znalazłam komend agentów.": "I found no agent commands.",
        "Nie udało mi się sprawdzić, co uruchamia Terminal, więc szukałam tylko w zwykłych miejscach.":
            "I couldn't check what Terminal runs, so I only looked in the usual places.",
        "%@: od poprzedniego sprawdzenia Terminal nie znajduje już tej komendy.":
            "%@: Terminal no longer finds this command since the previous check.",
        "%@: od poprzedniego sprawdzenia w Terminalu działa inna kopia.":
            "%@: Terminal runs another copy since the previous check.",
        "%@: na tym Macu są %@.": "%@: this Mac has %@.",
        "%@: nie udało mi się ustalić, która kopia działa w Terminalu.":
            "%@: I couldn't tell which copy Terminal runs.",
        "To tę kopię uruchamia Terminal.": "This is the copy Terminal runs.",
        "Terminal jej nie uruchamia.": "Terminal does not run it.",
        "Ta działa": "In use",
        "Nie udało mi się odczytać jej wersji.": "I couldn't read its version.",
        "Tę kopię aktualizuję w „Aktualizacjach” i tam obowiązują jej reguły.":
            "I update this copy in “Updates”, and its rules apply there.",
        "Zainstalował ją inny npm niż ten, który sprawdzam, więc jej nie zaktualizuję.":
            "Another npm than the one I check installed it, so I won't update it.",
        "Nie udało mi się ustalić, czy to mój npm ją zainstalował, więc jej nie zaktualizuję.":
            "I couldn't tell whether the npm I check installed it, so I won't update it.",
        "Aktualizuje ją instalator producenta, nie ja.": "The vendor's installer updates it, not me.",
        "Według producenta taka instalacja domyślnie sama aktualizuje się w tle. Ja jej nie zmieniam.":
            "According to the vendor, an install like this updates itself in the background by default. I don't change it.",
        "Według producenta zaktualizuje ją ponowne uruchomienie jego instalatora. Ja go nie uruchamiam.":
            "According to the vendor, running its installer again updates it. I don't run it.",
        "Aktualizuje ją aplikacja %@, nie ja.": "The app %@ updates it, not me.",
        "Należy do projektu w Twoim folderze, więc jej nie zmieniam.":
            "It belongs to a project in your folder, so I leave it alone.",
        "Zarządza nią menedżer wersji, więc jej nie zmieniam.": "A version manager looks after it, so I leave it alone.",
        "Nie potwierdziłam, z której paczki pochodzi, więc jej nie zaktualizuję.":
            "I couldn't confirm which package it comes from, so I won't update it.",
        "Nie wiem, kto ją zainstalował, więc jej nie zaktualizuję.":
            "I don't know what installed it, so I won't update it.",
        "instalator producenta": "vendor installer",
        "kopia w aplikacji %@": "copy inside %@",
        "nieustalone pochodzenie": "origin unknown",
        "zaktualizowano, ale Terminal uruchamia inną kopię — zobacz „Programy” w Narzędziach AI":
            "updated, but Terminal runs another copy — see “Programs” in AI Tools",
        "zaktualizowano, ale Terminal nadal uruchamia starą wersję — zobacz „Programy” w Narzędziach AI":
            "updated, but Terminal still runs the old version — see “Programs” in AI Tools",
        "zaktualizowano, ale nie wiem, którą kopię uruchamia Terminal": "updated, but I don't know which copy Terminal runs",
        "Sprawdź, co uruchamia Terminal": "Check what Terminal runs",
    ]
}
