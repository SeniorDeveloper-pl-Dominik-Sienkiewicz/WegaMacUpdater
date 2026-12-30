import Foundation

/// English for the AI Tools section: MCP servers.
extension Translations {
    static let aiToolsMCP: [String: String] = [
        // The page and its notes.
        "Nie wiem, ile masz serwerów MCP": "I don't know how many MCP servers you have",
        "Nie znalazłam serwerów MCP w ustawieniach Claude Code, Codex ani Gemini CLI.":
            "I found no MCP servers in the settings of Claude Code, Codex or Gemini CLI.",
        "Serwerów ustawionych w pojedynczych projektach nie czytam. Nie sprawdzam też, które serwery są wyłączone.":
            "I don't read servers set in single projects. I also don't check which servers are turned off.",
        "Codex: nie umiem odczytać listy pluginów, więc nie pokazuję serwerów, które z nich pochodzą.":
            "Codex: I can't read the list of plugins, so I don't show the servers that come from them.",
        "%@: te rozszerzenia też mogą dodawać serwery. Nie umiem ich jeszcze pokazać.":
            "%@: these extensions may add servers too. I can't show them yet.",
        "%@: nie wszystko umiem odczytać, więc serwerów może być więcej.":
            "%@: I can't read everything, so there may be more servers.",
        "%@: nie umiem odczytać serwerów. Plik jest uszkodzony albo ma format, którego nie znam. Niczego w nim nie zmieniłam.":
            "%@: I can't read the servers. The file is damaged or in a format I don't know. I changed nothing in it.",
        "%@: macOS nie pozwala mi odczytać serwerów.": "%@: macOS doesn't let me read the servers.",
        "%@: ustawienia leżą poza folderem tego programu, więc ich nie otwieram.":
            "%@: the settings are outside this program's folder, so I don't open them.",
        "%@, ustawienia administratora": "%@, administrator settings",
        "%@, lista pluginów": "%@, list of plugins",
        "%@, plugin %@": "%@, plugin %@",
        "%@, rozszerzenia": "%@, extensions",

        // How a server starts.
        "Pochodzi z pluginu": "Comes from a plugin",
        "Działa poza tym Makiem": "Runs outside this Mac",
        "Pakiet pobierany przy starcie": "Package fetched at start",
        "Skrypt na tym Macu": "Script on this Mac",
        "Program zainstalowany na tym Macu": "Program installed on this Mac",
        "Nie wiem, co uruchamia": "I don't know what it runs",

        // Why Wega can or cannot update it.
        "Ten serwer należy do pluginu %@. Zmienia się razem z nim, więc nie aktualizuję go osobno.":
            "This server belongs to the %@ plugin. It changes together with the plugin, so I don't update it separately.",
        "Ten serwer działa pod adresem w sieci. Aktualizuje go ten, kto go prowadzi, więc nie mam tu czego aktualizować.":
            "This server runs at a network address. Whoever runs it updates it, so I have nothing to update here.",
        "Ustawienia proszą o pakiet %@ dokładnie w wersji %@. Nie zmieniam ustawień, więc nie zaktualizuję tego serwera.":
            "The settings ask for the package %@ in exactly version %@. I don't change settings, so I won't update this server.",
        "Ustawienia nie podają dokładnej wersji pakietu %@. Jest ona wybierana przy starcie serwera, więc nie wiem, która działa, i nie aktualizuję jej.":
            "The settings give no exact version of the package %@. It is chosen when the server starts, so I don't know which one runs, and I don't update it.",
        "Ten serwer to skrypt. Nie wiem, skąd pochodzi, więc go nie aktualizuję.":
            "This server is a script. I don't know where it comes from, so I don't update it.",
        "Z ustawień nie wynika, co naprawdę uruchamia ten serwer, więc nie mogę go aktualizować.":
            "The settings don't show what this server really runs, so I can't update it.",
        "Ten serwer uruchamia program z narzędzia %@, zainstalowanego przez uv. Jego aktualizacja obejmie wszystkie serwery, które z niego korzystają: %@.":
            "This server runs a program of the tool %@, installed by uv. Updating it changes every server that uses it: %@.",
        "Ten serwer uruchamia program z pakietu %@ (%@). Korzystają z niego: %@. To jeden pakiet i jedna aktualizacja, a nowszą wersję pokażę w „Aktualizacjach”, jeśli ją znajdę.":
            "This server runs a program from the package %@ (%@). It is used by: %@. It is one package and one update, and I will show a newer version in “Updates” if I find one.",
        "Ten serwer uruchamia program z pakietu %@ (%@). Ten pakiet sprawdzam w „Aktualizacjach” i tam pokażę nowszą wersję, jeśli ją znajdę.":
            "This server runs a program from the package %@ (%@). I check this package in “Updates” and will show a newer version there if I find one.",
        "Nie wiem, którą kopię programu uruchamia ten serwer, więc nie wiem, z jakiego pakietu pochodzi, i go nie aktualizuję.":
            "I don't know which copy of the program this server runs, so I don't know which package it comes from, and I don't update it.",
        "Nie znalazłam programu, który ma uruchamiać ten serwer, więc nie mam czego aktualizować.":
            "I didn't find the program this server is set to run, so I have nothing to update.",
        "Program tego serwera leży wśród pakietów, ale nie potwierdziłam, z którego pochodzi. Dlatego go nie aktualizuję.":
            "This server's program lies among packages, but I couldn't confirm which one it comes from. That is why I don't update it.",
        "Program tego serwera zainstalował npm, ale nie potwierdziłam, że to ten npm, którym aktualizuję pakiety. Dlatego go nie aktualizuję.":
            "npm installed this server's program, but I couldn't confirm it is the npm I update packages with. That is why I don't update it.",
        "Program tego serwera należy do narzędzia, które samo wybiera wersje. Dlatego go nie aktualizuję.":
            "This server's program belongs to a tool that chooses versions by itself. That is why I don't update it.",
        "Program tego serwera jest częścią aplikacji i zmienia się razem z nią, więc nie aktualizuję go osobno.":
            "This server's program is part of an app and changes together with it, so I don't update it separately.",
        "Nie wiem, kto zainstalował program tego serwera, więc go nie aktualizuję.":
            "I don't know who installed this server's program, so I don't update it.",

        // Rows of the details panel.
        "Program": "Program",
        "Pakiet": "Package",
        "Ustawiony przez administratora": "Set by an administrator",

        // After an update of a package that servers use.
        "Korzystają z niego serwery MCP: %@.": "MCP servers that use it: %@.",
        "Wersja na dysku: %@.": "Version on disk: %@.",
        "Wersja na dysku: nadal starsza, %@.": "Version on disk: still an older one, %@.",
        "Wersja na dysku: niepotwierdzona.": "Version on disk: not confirmed.",
        "Działający program: nadal stary.": "Running program: still the old one.",
        "Działający program: nieustalony, bo nie wiem, czy to już nowa wersja.":
            "Running program: not established, because I can't tell if it is the new version yet.",
        "Połączenie: jeszcze nie z nową wersją.": "Connection: not with the new version yet.",
        "Połączenie: nieustalone.": "Connection: not established.",
        "Żeby zadziałała nowa wersja, połącz je ponownie: %@. Sama niczego nie uruchamiam ponownie.":
            "For the new version to work, connect them again: %@. I don't restart anything myself.",
        "w %@ wpisz /mcp": "in %@, type /mcp",
        "w %@ zacznij nową sesję": "in %@, start a new session",
    ]
}
