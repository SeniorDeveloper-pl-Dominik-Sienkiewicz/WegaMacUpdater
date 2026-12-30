import Foundation

/// English for the preview, the run and the result of a change of a skill, a uv tool or a model.
extension Translations {
    static let aiToolsChange: [String: String] = [
        "Pobierz ponownie…": "Download again…",
        "Cofnij aktualizację…": "Undo the update…",

        // The preview.
        "Nie cofnę tej aktualizacji": "I won't undo this update",
        "Cofnąć tę aktualizację?": "Undo this update?",
        "Zaktualizować %@?": "Update %@?",
        "Nie zaktualizuję %@": "I won't update %@",
        "Pobrać ponownie %@?": "Download %@ again?",
        "Nie pobiorę ponownie %@": "I won't download %@ again",
        "Cofnąć aktualizację %@?": "Undo the update of %@?",
        "Nie cofnę aktualizacji %@": "I won't undo the update of %@",
        "Pobierz ponownie": "Download again",

        // The plan.
        "Co to jest": "What it is",
        "Masz teraz": "You have now",
        "Po zmianie": "After the change",
        "nie wiem, co przyjdzie": "I don't know what will come",
        "Ten skill leży we wspólnym folderze. Zmiana obejmie każdego agenta, który z niego korzysta.":
            "This skill is in the shared folder. The change reaches every agent that uses it.",
        "Zmiana obejmie też innych agentów, jeśli korzystają z tego samego folderu.":
            "The change also reaches other agents if they use the same folder.",
        "Zmiana obejmie wszystkie programy, które korzystają z tego narzędzia, także serwery MCP. Razem z nim mogą się zmienić pakiety, których używa.":
            "The change reaches every program that uses this tool, MCP servers included. The packages it uses may change along with it.",
        "Zmiana obejmie wszystkie programy, które korzystają z tego modelu.": "The change reaches every program that uses this model.",
        "Ollama pobierze ten model jeszcze raz pod tym samym tagiem. Nikt nie powie z góry, ile to danych. Ja nie ładuję modelu do pamięci i niczego nie usuwam.":
            "Ollama will download this model again under the same tag. Nobody can tell in advance how much data that is. I neither load the model into memory nor delete anything.",
        "Bez drogi powrotnej": "No way back",
        "Najpierw odłożę kopię tego, co masz teraz. Przez 7 dni będzie można do niej wrócić, o ile nic innego tego nie zmieni. Potem już nie.":
            "First I'll set aside a copy of what you have now. For 7 days you can go back to it, as long as nothing else changes this. After that you can't.",
        "Nie umiem tego cofnąć. Poprzednich danych modelu może nie dać się odzyskać, a jeśli pod tym tagiem jest Twój własny model, nowy może go zastąpić.":
            "I can't undo this. The model's earlier data may not be recoverable, and if this tag holds a model of your own, the new one may replace it.",
        "Nie umiem tego cofnąć. Do tego, co masz teraz, nie będzie powrotu.": "I can't undo this. There will be no way back to what you have now.",
        "Zgadzam się na nową zawartość, chociaż nie widać jej przed instalacją":
            "I agree to the new content, although it can't be seen before the install",
        "Zgadzam się na pobieranie, chociaż nie wiadomo, ile to danych": "I agree to the download, although nobody knows how much data it is",

        // Why nothing changes.
        "Nie ma teraz czego zmieniać. Źródło nie podaje nic innego, niż masz.":
            "There is nothing to change right now. The source offers nothing other than what you have.",
        "Nie ma teraz czego cofać.": "There is nothing to undo right now.",
        "Nie widzę już na tym Macu tego, co miałam zmienić.": "I no longer see on this Mac what I was to change.",
        "Nie udało mi się teraz odczytać, co jest zainstalowane, więc niczego nie ruszam. Spróbuj jeszcze raz.":
            "I couldn't read what is installed right now, so I leave everything alone. Try again.",
        "Nie umiem tego zmienić, więc zostawiam to tak, jak jest.": "I have no way to change this, so I leave it as it is.",
        "Nie znalazłam programu, którym robi się tę zmianę, więc jej nie zacznę.":
            "I didn't find the program that makes this change, so I won't start it.",
        "Program, którym robi się tę zmianę, ma wersję, której jeszcze nie sprawdziłam. Wolę niczego nie zepsuć.":
            "The program that makes this change has a version I haven't checked yet. I'd rather not break anything.",
        "W tych plikach są zmiany zrobione na tym Macu, a nowa wersja by je zastąpiła. Zostawiam je.":
            "These files hold edits made on this Mac, and the new version would replace them. I leave them alone.",
        "Nie umiem potwierdzić, że nikt nie zmieniał tego skilla, więc go nie zastąpię.":
            "I can't confirm that nobody edited this skill, so I won't replace it.",
        "Nie umiem odczytać zapisu, skąd pochodzi ten skill, więc go nie zmieniam.":
            "I can't read the record of where this skill comes from, so I won't change it.",
        "To repozytorium Git nie ma ustawione, skąd brać nowe zmiany. Ustawisz to w Gicie.":
            "This Git repository isn't set up with a place to take new changes from. You can set that in Git.",
        "W Twoim repozytorium i w jego źródle są różne zmiany. Nie łączę ich za Ciebie, zrobisz to w Gicie.":
            "Your repository and its source hold different changes. I don't merge them for you; you can do it in Git.",
        "Z tego repozytorium korzysta coś więcej niż ten skill, więc nie zmienię go całego. Zaktualizujesz je w Gicie.":
            "More than this skill uses this repository, so I won't change all of it. You can update it in Git.",
        "To repozytorium ma własne skrypty, które Git uruchomiłby przy zmianie. Ja ich nie uruchamiam. Zaktualizujesz je w Gicie.":
            "This repository has scripts of its own that Git would run during the change. I don't run them. You can update it in Git.",
        "Nie mam połączenia ze źródłem. Sprawdź sieć i spróbuj jeszcze raz.":
            "I have no connection to the source. Check the network and try again.",
        "Źródło nie wpuszcza mnie bez logowania, a ja o dane logowania nie pytam.":
            "The source doesn't let me in without signing in, and I don't ask for sign-in details.",
        "Źródła nie ma już tam, skąd to pochodzi. Mogło zostać usunięte, przeniesione albo ukryte.":
            "The source is no longer where this came from. It may have been removed, moved or hidden.",
        "Ollama nie działa, a ja jej nie uruchamiam. Włącz ją i spróbuj jeszcze raz.":
            "Ollama isn't running, and I don't start it. Turn it on and try again.",
        "To Twój własny wariant modelu. Pod tą nazwą mógłby przyjść inny model i go zastąpić, więc go nie pobieram.":
            "This is your own variant of a model. Another model could come under this name and replace it, so I won't download it.",
        "Odkładam pobieranie.": "I'm putting the download off.",
        "To, co masz teraz, jest za duże, żebym odłożyła kopię. Bez niej nie zaczynam.":
            "What you have now is too large for me to set aside a copy. I don't start without one.",
        "Na dysku brakuje miejsca na kopię tego, co masz teraz. Zwolnij trochę i spróbuj jeszcze raz.":
            "The disk has no room for a copy of what you have now. Free some space and try again.",
        "Nie umiem potwierdzić, że odłożona kopia jest taka sama jak oryginał. Bez niej nie zaczynam.":
            "I can't confirm that the copy I set aside equals the original. I don't start without one.",
        "Nie mam już kopii tego, co było przedtem. Trzymam ją tylko przez 7 dni.":
            "I no longer have a copy of what was there before. I keep it for 7 days only.",
        "Kopia tego, co było przedtem, jest uszkodzona, więc jej nie przywrócę.":
            "The copy of what was there before is damaged, so I won't restore it.",
        "Po tamtej aktualizacji te pliki jeszcze się zmieniły. Cofnięcie usunęłoby te zmiany, więc ich nie ruszam.":
            "These files changed again after that update. Undoing it would remove those changes, so I leave them alone.",
        "Po tamtej aktualizacji była już następna zmiana. Cofnąć mogę tylko ostatnią.":
            "Another change came after that update. I can undo only the last one.",
        "Od tamtej aktualizacji zmieniły się uprawnienia do tych plików, więc nie przywracam kopii.":
            "The permissions of these files changed since that update, so I won't restore the copy.",

        // The run.
        "Przestaję czekać na Ollamę…": "No longer waiting for Ollama…",
        "Zatrzymuję…": "Stopping…",
        "Aktualizuję %@…": "Updating %@…",
        "Pobieram ponownie %@…": "Downloading %@ again…",
        "Cofam aktualizację %@…": "Undoing the update of %@…",
        "Zaraz zacznę. Jeśli trwa inna aktualizacja, czekam na jej koniec.":
            "I'll start in a moment. If another update is running, I'm waiting for it to end.",
        "Sprawdzam, czy od podglądu nic się nie zmieniło.": "Checking that nothing changed since the preview.",
        "Odkładam kopię tego, co masz teraz.": "Setting aside a copy of what you have now.",
        "Czekam, aż Ollama pobierze model.": "Waiting for Ollama to download the model.",
        "Przywracam poprzednią zawartość.": "Restoring what was there before.",
        "Robię zmianę.": "Making the change.",
        "Sprawdzam, co jest teraz zainstalowane.": "Checking what is installed now.",
        "Pobrano %@. Nie wiem, ile jeszcze zostało.": "Downloaded %@. I don't know how much is left.",
        "Pobrano %@ z %@": "Downloaded %@ of %@",
        "„Zatrzymaj” kończy tylko moje czekanie. Ollama może pobierać dalej.": "“Stop” only ends my waiting. Ollama may go on downloading.",

        // The end.
        "Bez zmiany": "No change",
        "Nie udało się": "Failed",
        "Nie potwierdzono": "Couldn't confirm",
        "Pobrano nową zawartość": "New content downloaded",
        "Cofnięto aktualizację": "Update undone",
        "Kopię tego, co było przedtem, trzymam przez 7 dni.": "I keep the copy of what was there before for 7 days.",
        "Zatrzymane, zanim cokolwiek się zmieniło.": "Stopped before anything changed.",
        "Inna zmiana jeszcze trwa, więc tej nie zaczęłam.": "Another change is still running, so I didn't start this one.",
        "Tuż przed startem nie udało mi się odczytać, co jest zainstalowane, więc niczego nie zmieniłam.":
            "Just before the start I couldn't read what is installed, so I changed nothing.",
        "Od podglądu coś się zmieniło, więc niczego nie ruszyłam. Otwórz podgląd jeszcze raz.":
            "Something changed since the preview, so I left everything alone. Open the preview again.",
        "Ta zmiana wymaga zgody, której nie mam, więc jej nie zaczęłam. Otwórz podgląd jeszcze raz.":
            "This change needs a consent I don't have, so I didn't start it. Open the preview again.",
        "Nie udało mi się zapisać, że zaczynam, więc niczego nie zmieniłam.": "I couldn't save that I was starting, so I changed nothing.",
        "Pod tym tagiem jest teraz inna zawartość niż przedtem.": "This tag now holds other content than before.",
        "Masz teraz co innego niż przedtem.": "You now have something other than before.",
        "Pod tym tagiem jest to samo, co było.": "This tag holds the same as it did.",
        "Pod tym tagiem jest teraz co innego, niż pokazywał podgląd.": "This tag now holds something other than the preview showed.",
        "Nic się nie zmieniło.": "Nothing changed.",
        "Nie umiem potwierdzić, co jest teraz pod tym tagiem.": "I can't confirm what this tag holds now.",
        "Nie umiem potwierdzić, co jest teraz zainstalowane.": "I can't confirm what is installed now.",
        "%@ kończy bez błędu.": "%@ finished without an error.",
        "%@ zgłasza błąd.": "%@ reports an error.",
        "Przywracanie kopii się nie udało.": "Restoring the copy failed.",
        "%@ odpowiada inaczej, niż się spodziewałam.": "%@ answers differently than I expected.",
        "Przywracanie kopii poszło inaczej, niż się spodziewałam.": "Restoring the copy went differently than I expected.",
        "Za długo nic się nie działo, więc przestałam czekać. Ollama może pobierać dalej.":
            "Nothing happened for too long, so I stopped waiting. Ollama may go on downloading.",
        "Trwało to za długo, więc przerwałam.": "It took too long, so I stopped it.",
        "Przestałam czekać. Ollama może pobierać dalej.": "I stopped waiting. Ollama may go on downloading.",
        "Zmiana została zatrzymana.": "The change was stopped.",
        "Połączenie z Ollamą się urwało. Sama nie próbuję drugi raz.": "The connection to Ollama broke off. I don't try a second time by myself.",
        "Połączenie się urwało. Sama nie próbuję drugi raz.": "The connection broke off. I don't try a second time by myself.",
        "Nie udało mi się uruchomić zmiany. Potrzebny program: %@.": "I couldn't start the change. The program it needs: %@.",
        "Nie udało mi się zacząć przywracania kopii.": "I couldn't start restoring the copy.",
        "Trzymaj tę wersję": "Keep this version",
        "Mogę zapamiętać regułę, która trzyma %@. Wtedy nie zaproponuję tej aktualizacji ponownie.":
            "I can save a rule that keeps %@. Then I won't offer this update again.",
    ]
}
