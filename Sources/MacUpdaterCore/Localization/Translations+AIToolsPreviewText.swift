import Foundation

/// English for the AI Tools section: what the author and the changed files say.
extension Translations {
    static let aiToolsPreviewText: [String: String] = [
        "Co pisze autor": "What the author says",
        "Co się zmienia w plikach": "What changes in the files",
        "Czytam…": "Reading…",
        "Nie udało mi się pobrać słów autora, więc nie wiem, co pisze o tej aktualizacji.":
            "I couldn't get the author's words, so I don't know what they say about this update.",
        "To słowa autora, nie moje. Nie sprawdzam, czy są prawdziwe.":
            "These are the author's words, not mine. I don't check whether they are true.",
        "To nie cały opis autora. Jego koniec się nie zmieścił.":
            "This is not the author's whole description. Its end did not fit.",
        "Nie znalazłam u autora opisu samej nowej wersji. Pokazuję tylko wydania przed nią.":
            "I found no description by the author of the new version itself. I show only the releases before it.",
        "Autor napisał coś jeszcze, ale nie wiem, którego wydania to dotyczy, więc tego nie pokazuję.":
            "The author wrote something more, but I don't know which release it is about, so I don't show it.",
        "Nie znalazłam u autora opisu wydań między Twoją wersją a nową. To nie znaczy, że nic się nie zmienia.":
            "I found no description by the author of the releases between your version and the new one. "
                + "That does not mean nothing changes.",
        "Nie udało mi się odczytać słów autora, więc nie wiem, co pisze o tej aktualizacji.":
            "I couldn't read the author's words, so I don't know what they say about this update.",
        "Nie udało mi się odczytać treści zmienionych plików. To nie znaczy, że nic się w nich nie zmienia.":
            "I couldn't read the changed files. That does not mean nothing changes in them.",
        "To nie wszystko: nie mam treści zmienionych plików. To nie znaczy, że nic się w nich nie zmienia.":
            "This is not everything: I don't have the text of the changed files. That does not mean nothing changes in them.",
        "To nie wszystko: części zmienionych plików tu nie ma. Nie wiem, co się w nich zmienia.":
            "This is not everything: some changed files are missing here. I don't know what changes in them.",
        "Nie widzę zmian w treści plików.": "I see no changes in the text of the files.",
        "To nie wszystkie linie tego pliku. Reszta się nie zmieściła.":
            "These are not all the lines of this file. The rest did not fit.",
        "Nie mam w tym pliku żadnej linii do pokazania.": "I have no line of this file to show.",
        "Nie umiem odczytać tego pliku jako tekstu, więc nie pokażę, co się w nim zmienia.":
            "I can't read this file as text, so I won't show what changes in it.",
        "Ten plik jest dla mnie za duży, więc nie pokażę, co się w nim zmienia.":
            "This file is too large for me, so I won't show what changes in it.",
        "Znak + to linia dodana, a znak − usunięta.": "The + sign marks an added line and the − sign a removed one.",
        "Niewidoczne znaki pokazuję jako ich kody, na przykład ⟨U+202E⟩.":
            "I show invisible characters as their codes, for example ⟨U+202E⟩.",
        "Znak ␍ na końcu linii to CR, czyli koniec linii w stylu Windows.":
            "The ␍ sign at the end of a line is CR, a Windows-style line ending.",
        "Znak ⊘ mówi, że za ostatnią linią pliku nie ma znaku końca linii.":
            "The ⊘ sign means that no line break follows the last line of the file.",
        "Gdzie widzę coś, co wygląda jak znany mi klucz, piszę [secret]. Nie każdy klucz rozpoznam.":
            "Where I see something that looks like a key I know, I write [secret]. I won't recognize every key.",
        "Nie pokazuję treści tego pliku, bo mogą w nim być klucze. To, co umiem powiedzieć o jego zmianach, jest na liście wyżej.":
            "I don't show what is in this file, because it can hold keys. What I can tell about its changes is on the list above.",
        "%@ (na końcu znak CR)": "%@ (ends with a CR character)",
        "%@ (bez znaku końca linii)": "%@ (no line break at the end)",
        "Znak … na początku albo końcu linii mówi, że jest za długa i pokazuję tylko jej część.":
            "The … sign at the start or end of a line means it is too long and I show only a part of it.",
        "Nie porównałam tego pliku do końca. Wśród linii usuniętych i dodanych mogą być takie, które się nie zmieniły.":
            "I did not compare this file to the end. Some lines shown as removed and added may not have changed.",
        "%@ (tylko część długiej linii)": "%@ (only a part of a long line)",
        "Dodana linia: %@": "Added line: %@",
        "Usunięta linia: %@": "Removed line: %@",
        "Pominięte niezmienione linie": "Unchanged lines left out",
    ]
}
