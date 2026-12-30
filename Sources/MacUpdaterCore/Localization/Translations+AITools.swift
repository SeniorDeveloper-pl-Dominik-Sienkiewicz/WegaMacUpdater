import Foundation

/// English for the AI Tools section: Claude Code plugins and their catalogs. Counted texts have their
/// forms in `Plurals.swift`.
extension Translations {
    static let aiTools: [String: String] = [
        // Section, band and sidebar.
        "Narzędzia AI": "AI Tools",
        "Pluginy Claude Code": "Claude Code plugins",
        "%@ z nowszą wersją": "%@ with a newer version",
        "Czytam dane Claude Code…": "Reading Claude Code data…",
        "Sprawdzono %@ · z plików Claude Code na tym Macu, bez połączenia z siecią":
            "Checked %@ · from Claude Code's files on this Mac, without a network connection",
        "reguła ukrywa aktualizację": "a rule hides the update",
        "Obwąchuję Twoje narzędzia AI.": "Sniffing around your AI tools.",
        "aktualizacja programów lub pluginów": "update of apps, packages or plugins",

        // Plugin list.
        "Nowsza w katalogu": "Newer in the catalog",
        "Nie wiem, która nowsza": "Can't tell which is newer",
        "Uszkodzony katalog": "Damaged catalog",
        "Nie ustalono": "Not determined",
        "Zgodna z katalogiem": "Matches the catalog",
        "W katalogu starsza": "Older in the catalog",
        "wyłączony": "turned off",
        "bez wersji": "no version",
        "Pokazuję pluginy zainstalowane dla Ciebie.": "I show the plugins installed for you.",
        "Żaden plugin nie wymaga uwagi.": "No plugin needs attention.",
        "Żaden plugin nie ma nowszej wersji w katalogu.": "No plugin has a newer version in the catalog.",

        // Details panel.
        "Masz %@, a w katalogu z %@ jest %@.": "You have %@, and the catalog from %@ has %@.",
        "Masz %@, a w katalogu jest %@.": "You have %@, and the catalog has %@.",
        "Masz %@, tyle samo co w katalogu z %@.": "You have %@, the same as in the catalog from %@.",
        "Masz %@, tyle samo co w katalogu.": "You have %@, the same as in the catalog.",
        "Masz %@. Katalog z %@ podaje dla tego pluginu tylko rewizję, tę samą co Twoja.":
            "You have %@. The catalog from %@ gives only a revision for this plugin, the same as yours.",
        "Masz %@. Katalog podaje dla tego pluginu tylko rewizję, tę samą co Twoja.":
            "You have %@. The catalog gives only a revision for this plugin, the same as yours.",
        "Masz rewizję %@, tę samą co w katalogu z %@.": "You have revision %@, the same as in the catalog from %@.",
        "Masz rewizję %@, tę samą co w katalogu.": "You have revision %@, the same as in the catalog.",
        "Masz %@, a w katalogu z %@ jest %@. Nie proponuję cofania wersji.":
            "You have %@, and the catalog from %@ has %@. I don't suggest going back.",
        "Masz %@, a w katalogu jest %@. Nie proponuję cofania wersji.":
            "You have %@, and the catalog has %@. I don't suggest going back.",
        "W katalogu": "In the catalog",
        "Katalog": "Catalog",
        "Katalog z dnia": "Catalog date",
        "Data katalogu: Nie ustalono": "Catalog date: Not determined",
        "Zakres": "Scope",
        "Dla Ciebie, we wszystkich projektach": "For you, in all projects",
        "Włączony": "On",
        "Wyłączony": "Off",
        "Auto-aktualizacja": "Automatic update",
        "Włączona": "On",
        "Wyłączona": "Off",
        "Sprawdzono": "Checked",
        "Co zawiera": "Contents",
        "Skille": "Skills",
        "Agenci": "Agents",
        "Hooki": "Hooks",
        "Wybierz plugin, żeby zobaczyć szczegóły.": "Select a plugin to see its details.",

        // Attention reasons. The sentence about the whole catalog follows two of the texts about another revision.
        "Ten plugin nie ma numeru wersji. W katalogu jest inna rewizja niż u Ciebie, ale z samych rewizji nie widać, która jest nowsza.":
            "This plugin has no version number. The catalog has a different revision than you, but revisions alone don't show which is newer.",
        "Rewizja dotyczy całego katalogu, więc sam plugin mógł się nie zmienić.":
            "The revision covers the whole catalog, so the plugin itself may not have changed.",
        "Ani plugin, ani katalog %@ nie podaje wersji, więc nie mam czego porównać.":
            "Neither the plugin nor the %@ catalog states a version, so I have nothing to compare.",
        "Nie umiem odczytać katalogu %@. Widzę zainstalowaną wersję %@, ale nie wiem, czy jest nowsza.":
            "I can't read the %@ catalog. I see the installed version %@, but I don't know whether there is a newer one.",
        "Nie umiem odczytać katalogu %@, więc nie mam z czym porównać.":
            "I can't read the %@ catalog, so I have nothing to compare with.",
        "Masz %@, a katalog podaje dla tego pluginu tylko rewizję, inną niż Twoja. Nie widać z niej, która jest nowsza.":
            "You have %@, and the catalog gives only a revision for this plugin, different from yours. It doesn't show which is newer.",
        "Katalog %@ leży poza folderem ~/.claude, więc go nie otwieram i nie znam jego wersji.":
            "The %@ catalog is outside the ~/.claude folder, so I don't open it and don't know its version.",
        "W katalogu %@ nie ma tego pluginu, więc nie mam z czym porównać.":
            "The %@ catalog doesn't list this plugin, so I have nothing to compare with.",
        "Claude Code nie zna katalogu %@, więc nie mam z czym porównać.":
            "Claude Code doesn't know the %@ catalog, so I have nothing to compare with.",
        "Nie umiem odczytać listy katalogów Claude Code, więc nie mam z czym porównać.":
            "I can't read Claude Code's list of catalogs, so I have nothing to compare with.",
        "Nie umiem odczytać tego pluginu w katalogu %@, więc nie mam z czym porównać.":
            "I can't read this plugin in the %@ catalog, so I have nothing to compare with.",
        "Masz %@, a katalog %@ nie podaje wersji, więc nie mam z czym porównać.":
            "You have %@, and the %@ catalog states no version, so I have nothing to compare with.",
        "Nie wiem, którą wersję masz. W katalogu jest %@.": "I don't know which version you have. The catalog has %@.",
        "Masz %@, a w katalogu jest rewizja %@. Nie umiem porównać wersji z rewizją.":
            "You have %@, and the catalog has revision %@. I can't compare a version with a revision.",
        "Masz rewizję %@, a w katalogu jest %@. Nie umiem porównać wersji z rewizją.":
            "You have revision %@, and the catalog has %@. I can't compare a version with a revision.",
        "Masz %@, a w katalogu jest %@. Nie umiem powiedzieć, która jest nowsza.":
            "You have %@, and the catalog has %@. I can't tell which is newer.",
        "Wpis tego pluginu jest niepełny, więc nie wiem, skąd pochodzi.":
            "This plugin's entry is incomplete, so I don't know where it comes from.",
        "Claude Code ma dla tego pluginu wpisy z różnymi wersjami, więc nie wiem, która działa.":
            "Claude Code has entries with different versions for this plugin, so I don't know which one is in use.",
        "Claude Code ma dla tego pluginu wpisy z różnymi rewizjami, więc nie wiem, która działa.":
            "Claude Code has entries with different revisions for this plugin, so I don't know which one is in use.",

        // Catalog card and refresh dialog.
        "Katalogi": "Catalogs",
        "Stąd Claude Code bierze pluginy. Porównuję z kopią zapisaną na tym Macu.":
            "This is where Claude Code gets plugins. I compare with the copy saved on this Mac.",
        "Katalog z %@": "Catalog from %@",
        "Folder na tym Macu": "Folder on this Mac",
        "Odśwież katalog…": "Refresh catalog…",
        "Odświeżyć katalog %@?": "Refresh the %@ catalog?",
        "%@: katalog %@": "%@: %@ catalog",
        "Naciśnij Return, aby pokazać szczegóły, lub spację, aby zaznaczyć do aktualizacji.":
            "Press Return to show details, or Space to select for updating.",
        "Uruchomię Claude Code, a on pobierze katalog z %@.":
            "I will start Claude Code, and it will download the catalog from %@.",
        "Uruchomię Claude Code, a on pobierze ten katalog z jego źródła.":
            "I will start Claude Code, and it will download this catalog from its source.",
        "Zmieni się zapisana kopia tego katalogu. Ja nie zmienię żadnego zainstalowanego pluginu.":
            "The saved copy of this catalog will change. I won't change any installed plugin.",
        "Później Claude Code może sam pobrać pliki nowszych wersji, a przy włączonej auto-aktualizacji także je zainstalować.":
            "Later, Claude Code may download files of newer versions by itself and, with automatic updates on, install them too.",
        "Odświeżam katalog…": "Refreshing the catalog…",
        "Zatrzymaj": "Stop",
        "Spróbuj ponownie…": "Try again…",
        "Nie umiem odczytać tego katalogu": "I can't read this catalog",
        "Nie umiem odczytać listy katalogów Claude Code.": "I can't read Claude Code's list of catalogs.",
        "Nie udało się odświeżyć katalogu. Sprawdź sieć i dostęp do źródła.":
            "The catalog couldn't be refreshed. Check the network and your access to the source.",
        "Odświeżanie trwało za długo, więc je przerwałam.": "The refresh took too long, so I stopped it.",
        "Nie znalazłam polecenia claude, więc nie odświeżę katalogu.":
            "I didn't find the claude command, so I can't refresh the catalog.",
        "Zostaje katalog z %@.": "The catalog from %@ stays.",
        "Ten katalog to folder na tym Macu, więc nie ma czego pobierać.":
            "This catalog is a folder on this Mac, so there is nothing to download.",
        "Nazwa tego katalogu ma znaki, których nie przekażę do polecenia.":
            "This catalog's name has characters that I won't pass to a command.",
        "Poczekaj, aż skończę odświeżać katalog %@.": "Wait until I finish refreshing the %@ catalog.",
        "Claude Code nie zna tego katalogu.": "Claude Code doesn't know this catalog.",
        "Claude Code odpowiedział inaczej, niż się spodziewałam.": "Claude Code answered in a way I didn't expect.",

        // Previous result and states without a list.
        "Poprzedni wynik z %@ · %@": "Previous result from %@ · %@",
        "Nie udało się teraz odczytać danych Claude Code": "Claude Code data can't be read right now",
        "Pokazuję wynik z %@. Mógł się zmienić.": "This is the result from %@. It may have changed.",
        "Wynik z %@.": "Result from %@.",
        "0 pluginów Claude Code zainstalowanych dla Ciebie": "0 Claude Code plugins installed for you",
        "Nie masz jeszcze pluginów": "You have no plugins yet",
        "Znalazłam Claude Code, ale nie ma w nim pluginów zainstalowanych dla Ciebie.":
            "I found Claude Code, but it has no plugins installed for you.",
        "Nie znalazłam Claude Code": "I didn't find Claude Code",
        "Nie widzę jego danych na tym Macu. Sprawdzanie aplikacji działa jak zwykle.":
            "I don't see its data on this Mac. Checking apps works as usual.",
        "Nie mam dostępu do danych Claude Code": "I have no access to Claude Code data",
        "macOS nie pozwala mi czytać folderu ~/.claude. Sprawdź uprawnienia tego folderu.":
            "macOS doesn't let me read the ~/.claude folder. Check the folder's permissions.",
        "Nie umiem odczytać danych Claude Code": "I can't read Claude Code data",
        "Lista pluginów jest uszkodzona albo zapisana w formacie, którego nie znam. Niczego w niej nie zmieniłam.":
            "The plugin list is damaged or saved in a format I don't know. I changed nothing in it.",
        "Nie sprawdzam narzędzi AI": "I'm not checking AI tools",
        "Sprawdzanie narzędzi AI jest wyłączone w ustawieniach. Niczego tu nie czytam i nic stąd nie wlicza się do liczników.":
            "Checking AI tools is turned off in Settings. I read nothing here, and nothing from here is counted.",
        "Otwórz ustawienia": "Open Settings",

        // Settings card.
        "Wega sprawdza pluginy, skille, programy, rozszerzenia, serwery MCP i modele na tym Macu. Bez Twojej zgody niczego nie instaluje i nie aktualizuje.":
            "Wega checks the plugins, skills, programs, extensions, MCP servers and models on this Mac. It installs and updates nothing without your consent.",
        "Sprawdzaj narzędzia AI": "Check AI tools",
        "Znalazłam Claude Code. Sprawdzam pluginy przy każdym sprawdzaniu aktualizacji, także w tle. Katalogi odświeżam tylko wtedy, gdy o to poprosisz.":
            "I found Claude Code. I check the plugins with every update check, also in the background. I refresh catalogs only when you ask me to.",
        "Nie sprawdzam narzędzi AI i nie wliczam ich do liczników.": "I don't check AI tools and don't count them.",
        "Nie znalazłam Claude Code na tym Macu. Gdy się pojawi, zacznę sprawdzać jego pluginy.":
            "I didn't find Claude Code on this Mac. When it appears, I'll start checking its plugins.",

        // Menu bar.
        "Narzędzia AI · Claude Code": "AI Tools · Claude Code",
        "Aplikacje są aktualne": "Apps are up to date",

        // Read by VoiceOver only.
        "masz %@, w katalogu %@": "you have %@, the catalog has %@",
    ]
}
