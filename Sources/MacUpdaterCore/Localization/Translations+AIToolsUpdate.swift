import Foundation

/// English for the AI Tools section: the preview, the consent and the run of plugin updates.
extension Translations {
    static let aiToolsUpdate: [String: String] = [
        // Buttons in the list and the details panel.
        "Aktualizuj…": "Update…",
        "Aktualizuj wybrane": "Update selected",
        "Wybrane: %@": "Selected: %@",
        "Wybierz %@ do aktualizacji": "Select %@ for update",
        "Nie znalazłam polecenia claude, więc nie zaktualizuję pluginu.":
            "I didn't find the claude command, so I can't update the plugin.",

        // Preview.
        "Sprawdzam, co się zmieni…": "Checking what will change…",
        "Zaktualizować wybrane pluginy?": "Update the selected plugins?",
        "Zaktualizować plugin %@?": "Update the %@ plugin?",
        "Te pluginy aktualizuję tylko pojedynczo": "I update these plugins only one at a time",
        "Aktualizuj osobno…": "Update on its own…",
        "Nie zaktualizuję wybranych pluginów": "I won't update the selected plugins",
        "Nie zaktualizuję pluginu %@": "I won't update the %@ plugin",
        "Uruchomię Claude Code, a on pobierze najnowszą wersję, jaką znajdzie. Nie gwarantuję, że będzie to dokładnie ta z podglądu. Nie ma też drogi powrotnej do obecnej wersji.":
            "I will start Claude Code, and it will download the newest version it finds. I can't guarantee it will be exactly the one shown here. There is also no way back to the present version.",
        "Aktualizuj: %@": "Update %@",
        "Dla jednego projektu": "For one project",
        "Dla Ciebie, w jednym projekcie": "For you, in one project",
        "Ustawiony przez organizację": "Set by your organization",
        "Nie można zweryfikować zmian, więc aktualizuję go tylko osobno.":
            "The changes can't be verified, so I update it only on its own.",
        "Nie umiem sprawdzić, czy jego pliki były zmieniane, więc aktualizuję go tylko osobno.":
            "I can't check whether its files were edited, so I update it only on its own.",
        "Nie ma teraz czego aktualizować. Katalog nie podaje innej wersji, którą mogę zaproponować.":
            "There is nothing to update right now. The catalog states no other version I could offer.",
        "Nie udało mi się teraz odczytać danych tego pluginu, więc go nie aktualizuję. Spróbuj jeszcze raz.":
            "I couldn't read this plugin's data right now, so I won't update it. Try again.",
        "Katalog podaje coś innego, niż masz, ale nie umiem powiedzieć, czy to nowsza wersja.":
            "The catalog has something other than you do, but I can't tell whether it is newer.",

        // What changes.
        "%@: nowe": "%@: new",
        "%@: zmienione": "%@: changed",
        "%@: usunięte": "%@: removed",
        "Serwery MCP w pluginie": "MCP servers in the plugin",
        "Skrypty w pluginie": "Scripts in the plugin",
        "Instrukcje dla Claude": "Instructions for Claude",
        "Dostępy pluginu": "The plugin's access",
        "i jeszcze: %@": "and %@ more",
        "Hooki Claude Code uruchamia sam, w wybranych chwilach pracy.":
            "Claude Code runs hooks by itself, at set moments of its work.",
        "Serwer MCP daje Claude Code narzędzia i może łączyć się z siecią.":
            "An MCP server gives Claude Code tools and may connect to the network.",
        "Nie widzę zmian w hookach, serwerach MCP, skryptach, narzędziach, instrukcjach ani dostępach.":
            "I see no changes in hooks, MCP servers, scripts, tools, instructions or access.",
        "Nie można zweryfikować zmian": "The changes can't be verified",
        "Nie wiem, co ta aktualizacja zmieni. Może przynieść nowe hooki i serwery MCP.":
            "I don't know what this update will change. It may bring new hooks and MCP servers.",
        "Pokazuję tylko to, co udało mi się porównać. Reszta może zawierać nowe hooki i serwery MCP.":
            "I show only what I could compare. The rest may hold new hooks and MCP servers.",

        // Consent.
        "Zgadzam się na te hooki": "I agree to these hooks",
        "Zgadzam się na wszystkie zmiany, także na hooki i to, czego nie widać":
            "I agree to all changes, including hooks and what isn't shown",
        "Zgadzam się, że moje zmiany w plikach mogą nie przejść do nowej wersji":
            "I agree that my edits to the files may not carry over to the new version",
        "Zacznę dopiero, gdy zaznaczysz wszystkie zgody. Plugin, na który się nie zgadzasz, odznacz na liście.":
            "I start only once every consent is ticked. If you don't agree to a plugin, untick it in the list.",
        "Nie wiem, czy pliki pluginu były zmieniane": "I don't know whether the plugin's files were edited",
        "Nie umiem tego sprawdzić. Jeśli ktoś je zmieniał, nowa wersja nie będzie miała tych zmian. Według dokumentacji Claude Code folder poprzedniej wersji zostaje na dysku jeszcze co najmniej 14 dni.":
            "I can't check that. If anyone edited them, the new version won't have those edits. Claude Code's documentation says the previous version's folder stays on disk for at least 14 more days.",

        // Why a plugin is not updated from here.
        "Tym pluginem zarządza Twoja organizacja, więc go nie ruszam. O aktualizację zapytaj jej administratora.":
            "Your organization manages this plugin, so I leave it alone. Ask its administrator about the update.",
        "Aktualizuję tylko pluginy zainstalowane dla Ciebie we wszystkich projektach, a ten ma inny zakres. Zrobisz to w Claude Code, w menu /plugin.":
            "I update only plugins installed for you in all projects, and this one has another scope. You can do it in Claude Code, in the /plugin menu.",
        "Nazwa pluginu albo jego katalogu ma znaki, których nie przekażę do polecenia. Zaktualizujesz go w Claude Code, w menu /plugin.":
            "The name of the plugin or its catalog has characters that I won't pass to a command. You can update it in Claude Code, in the /plugin menu.",
        "Nie umiem potwierdzić, skąd pochodzi ten plugin albo czego wymaga jego źródło, więc go nie aktualizuję. Jego katalog sprawdzisz w Claude Code, w menu /plugin.":
            "I can't confirm where this plugin comes from or what its source asks for, so I won't update it. You can check its catalog in Claude Code, in the /plugin menu.",
        "Ustawienia Claude Code podają dla tego pluginu dwa różne źródła. Nie zgaduję, które jest właściwe. Sprawdź katalogi w Claude Code, w menu /plugin.":
            "Claude Code's settings name two different sources for this plugin. I won't guess which one is right. Check the catalogs in Claude Code, in the /plugin menu.",
        "Nie umiem potwierdzić, która wersja jest zainstalowana, więc jej nie aktualizuję. Zrobisz to w Claude Code, w menu /plugin.":
            "I can't confirm which version is installed, so I won't update it. You can do it in Claude Code, in the /plugin menu.",
        "Pliki tego pluginu zmieniły się po instalacji, a aktualizacja mogłaby te zmiany usunąć. Zachowaj, co potrzebne, i zaktualizuj go w Claude Code, w menu /plugin.":
            "This plugin's files changed after the install, and an update could remove those changes. Save what you need and update it in Claude Code, in the /plugin menu.",
        "Ten plugin wymaga uruchomienia polecenia dostawcy, a ja takich poleceń nie uruchamiam. Zdecydujesz o tym w Claude Code, w menu /plugin.":
            "This plugin asks for a command of its vendor to run, and I don't run such commands. You can decide about it in Claude Code, in the /plugin menu.",
        "Źródło tego pluginu wymaga danych logowania, a ja o nie nie pytam i ich nie przekazuję. Zaktualizujesz go w Claude Code, w menu /plugin.":
            "This plugin's source asks for sign-in details, and I neither ask for them nor pass them on. You can update it in Claude Code, in the /plugin menu.",

        // Run and result.
        "Aktualizuję pluginy…": "Updating plugins…",
        "Zatrzymuję aktualizację pluginów…": "Stopping the plugin update…",
        "Pluginy zaktualizowane": "Plugins updated",
        "Aktualizacja pluginów zatrzymana": "Plugin update stopped",
        "Nie wszystko się zaktualizowało": "Not everything was updated",
        "Zaktualizowane: %@": "Updated: %@",
        "Do sprawdzenia: %@": "To check: %@",
        "Nie zaczęte: %@": "Not started: %@",
        "Otwarte sesje Claude Code jeszcze nie widzą zmian. Wpisz w nich /reload-plugins albo zacznij nową sesję.":
            "Open Claude Code sessions don't see the changes yet. Type /reload-plugins in them or start a new session.",
        "Czeka na swoją kolej": "Waiting its turn",
        "Właśnie aktualizuję": "Updating now",
        "Nie zaczęto": "Not started",
        "Wersja bez zmian": "Version unchanged",
        "Inna niż w podglądzie": "Not the one shown",
        "Aktualizacja nieudana": "Update failed",
        "Stan niepotwierdzony": "Not confirmed",
        "Nie zaczęłam, bo aktualizacja została wcześniej zatrzymana.":
            "I didn't start it, because the update was stopped earlier.",
        "Nie zaczęłam, bo po poprzednim pluginie nie wiem, w jakim stanie jest ich wspólny katalog.":
            "I didn't start it, because after an earlier plugin I can't tell the state of the catalog they share.",
        "Nie zaczęłam, bo nie wszystko w tym pluginie dało się sprawdzić. Zaktualizuję go tylko osobno.":
            "I didn't start it, because not everything about this plugin could be checked. I update it only on its own.",
        "Zatrzymane, zanim uruchomiłam polecenie.": "Stopped before I ran the command.",
        "Inna aktualizacja tego pluginu jeszcze trwa, więc drugiej nie zaczęłam.":
            "Another update of this plugin is still running, so I didn't start a second one.",
        "Nie znalazłam polecenia claude, więc niczego nie uruchomiłam.":
            "I didn't find the claude command, so I ran nothing.",
        "Tuż przed startem nie udało mi się odczytać danych pluginu, więc niczego nie uruchomiłam.":
            "Just before the start I couldn't read the plugin's data, so I ran nothing.",
        "Tuż przed startem nie było już czego aktualizować, więc niczego nie uruchomiłam.":
            "Just before the start there was nothing left to update, so I ran nothing.",
        "Od podglądu coś się zmieniło: %@. Niczego nie uruchomiłam. Otwórz podgląd jeszcze raz.":
            "Something changed since the preview: %@. I ran nothing. Open the preview again.",
        "Ta aktualizacja wymaga zgody, której nie mam. Niczego nie uruchomiłam. Otwórz podgląd jeszcze raz.":
            "This update needs a consent I don't have. I ran nothing. Open the preview again.",
        "Nie udało mi się zapisać, że zaczynam, więc niczego nie uruchomiłam.":
            "I couldn't save that I was starting, so I ran nothing.",
        "nie ma już aktualizacji": "there is no update any more",
        "sam plugin": "the plugin itself",
        "jego zakres": "its scope",
        "jego źródło": "its source",
        "zainstalowana wersja": "the installed version",
        "wersja w katalogu": "the version in the catalog",
        "lista zmian": "the list of changes",
        "Claude Code zgłosił, że się udało, ale wersja się nie zmieniła. Nadal masz %@.":
            "Claude Code reported success, but the version didn't change. You still have %@.",
        "Masz teraz %@.": "You now have %@.",
        "Nadal masz %@.": "You still have %@.",
        "Zainstalowana jest teraz inna wersja niż ta z podglądu.": "The installed version is now a different one than shown in the preview.",
        "Plugin nie został zaktualizowany.": "The plugin wasn't updated.",
        "Nie umiem potwierdzić, co jest teraz zainstalowane. Sprawdź to w Claude Code, w menu /plugin.":
            "I can't confirm what is installed now. Check it in Claude Code, in the /plugin menu.",
        "Claude Code zgłosił, że się udało.": "Claude Code reported success.",
        "Claude Code zgłosił błąd.": "Claude Code reported an error.",
        "Aktualizacja trwała za długo, więc ją przerwałam.": "The update took too long, so I stopped it.",
        "Polecenie zostało zatrzymane.": "The command was stopped.",
        "Nie udało mi się uruchomić polecenia claude.": "I couldn't start the claude command.",
    ]
}
