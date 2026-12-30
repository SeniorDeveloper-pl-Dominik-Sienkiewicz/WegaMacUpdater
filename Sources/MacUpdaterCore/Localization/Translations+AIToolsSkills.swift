import Foundation

/// English for the AI Tools section: skills.
extension Translations {
    static let aiToolsSkills: [String: String] = [
        "Folder wspólny":
            "Shared folder",
        "Foldery agentów":
            "Agent folders",
        "Z pluginów":
            "From plugins",
        "Z Twoich projektów":
            "From your projects",
        "Przynoszone przez programy":
            "Brought by apps",
        "Dowiązania, które nie dają skilla":
            "Links that give no skill",
        "Nie umiem ustalić, skąd pochodzi.":
            "I cannot tell where it came from.",
        "Zainstalowany przez Skills CLI.":
            "Installed by the Skills CLI.",
        "Przyszedł z pluginem %@. Zmienia się razem z nim i nie ma osobnej aktualizacji.":
            "It came with the plugin %@. It changes together with it and has no update of its own.",
        "Leży w Twojej własnej kopii Git.":
            "It lives in your own Git working copy.",
        "To zwykły skopiowany folder, bez zapisu, skąd pochodzi.":
            "It is a plain copied folder, with no record of where it came from.",
        "Zgadza się z ostatnim commitem.":
            "It matches the last commit.",
        "Zgadza się z tym, co zapisano przy instalacji.":
            "It matches what was recorded at the install.",
        "Różni się od ostatniego commitu. Listę plików masz niżej.":
            "It differs from the last commit. The files are listed below.",
        "Bez znanego pochodzenia nie mam z czym go porównać.":
            "Without a known origin I have nothing to compare it with.",
        "Plugin podmienia go w całości, więc nie porównuję go osobno.":
            "The plugin replaces it as a whole, so I do not compare it on its own.",
        "Nikt nie zapisał, jak wyglądał na początku, więc nie wiem, czy coś się w nim zmieniło.":
            "Nobody recorded how it looked at first, so I do not know whether anything in it has changed.",
        "Zapis z instalacji ma formę, której nie znam, więc nie umiem go porównać.":
            "The install record has a form I do not know, so I cannot compare it.",
        "Różni się od zapisu z instalacji, ale instalator mógł sam pominąć część plików, więc nie umiem powiedzieć, czy ktoś go zmieniał.":
            "It differs from the install record, but the installer may have left some files out itself, so I cannot tell whether anyone edited it.",
        "Zapis z instalacji nie obejmuje wszystkich plików, więc nie umiem powiedzieć, czy coś się zmieniło.":
            "The install record does not cover every file, so I cannot tell whether anything has changed.",
        "Nie udało mi się przeczytać wszystkich jego plików, więc go nie porównałam.":
            "I could not read all of its files, so I did not compare it.",
        "Ma w sobie coś, czego nie umiem porównać: za dużo danych, dowiązanie albo nietypowy plik.":
            "It holds something I cannot compare: too much data, a link or an unusual file.",
        "Do porównania potrzebuję Gita z narzędzi wiersza poleceń Apple, a tu ich nie ma.":
            "To compare it I need Git from Apple's Command Line Tools, and they are not here.",
        "Git nie dał mi odpowiedzi, więc nie mam porównania.":
            "Git gave me no answer, so I have no comparison.",
        "Nie ma go w ostatnim commicie, więc nie mam z czym go porównać.":
            "It is not in the last commit, so I have nothing to compare it with.",
        "Git przekształca te pliki, więc różnica nie musi oznaczać Twojej zmiany.":
            "Git converts these files, so a difference need not mean you changed anything.",
        "Dowiązanie prowadzi donikąd.":
            "The link leads nowhere.",
        "Dowiązania prowadzą w kółko i nigdzie się nie kończą.":
            "The links go in circles and never end.",
        "Dowiązanie prowadzi poza foldery, które otwieram.":
            "The link leads outside the folders I open.",
        "Nie udało mi się sprawdzić, dokąd prowadzi to dowiązanie.":
            "I could not check where this link leads.",
        "To prowadzi poza foldery, które otwieram.":
            "This leads outside the folders I open.",
        "macOS nie pozwala mi tego czytać.":
            "macOS does not let me read this.",
        "Nie da się tego przeczytać.":
            "This cannot be read.",
        "Jest zapisane w formacie, którego nie znam.":
            "It is written in a format I do not know.",
        "Plugin wskazuje też własne miejsca na skille, więc lista może być niepełna.":
            "The plugin also names places of its own for skills, so the list may be incomplete.",
        "Skill %@ (%@)":
            "Skill %@ (%@)",
        "Folder skilli (%@)":
            "Skills folder (%@)",
        "Zapis instalacji Skills CLI":
            "Skills CLI install record",
        "Lista pluginów Claude Code":
            "Claude Code plugin list",
        "Plugin %@":
            "Plugin %@",
        "folder wspólny":
            "shared folder",
        "Leży w folderze wspólnym, który czytają też Codex, Gemini CLI i Cursor. Zmiana w nim dotyczy każdego agenta, który go używa.":
            "It is in the shared folder, which Codex, Gemini CLI and Cursor also read. A change there affects every agent that uses it.",
        "Leży w folderze wspólnym projektu %@. Zmiana dotyczy każdego agenta, który go tam czyta.":
            "It is in the shared folder of the project %@. A change affects every agent that reads it there.",
        "Należy do projektu %@. Używa go: %@.":
            "It belongs to the project %@. Used by: %@.",
        "Używają go: %@. To jeden folder, więc zmiana dotyczy każdego z nich.":
            "Used by: %@. It is one folder, so a change affects each of them.",
        "Używa go: %@.":
            "Used by: %@.",
        "Nie zdążyłam sprawdzić, czy się zmienił.":
            "I did not get to checking whether it has changed.",
        "Pod tą samą nazwą jest jeszcze inny folder, więc to możliwy duplikat. Niczego nie łączę.":
            "Another folder carries the same name, so this is a possible duplicate. I merge nothing.",
        "projekt %@":
            "project %@",
        "możliwy duplikat":
            "possible duplicate",
        "Od programu":
            "From the app",
        "Przynosi go i sam podmienia program %@, więc nic przy nim nie robię.":
            "%@ brings it and replaces it itself, so I do nothing with it.",
        "Nie działa":
            "Does not work",
        "Bez zmian":
            "Unchanged",
        "Zmieniony":
            "Changed",
        "Z pluginu":
            "From a plugin",
        "Nie wiem":
            "I do not know",
        "Niesprawdzony":
            "Not checked",
        "Dodany plik":
            "Added file",
        "Usunięty plik":
            "Removed file",
        "Zmieniony plik":
            "Changed file",
        "I jeszcze":
            "And also",
        "ze zmianami: %@":
            "with changes: %@",
        "możliwe duplikaty: %@":
            "possible duplicates: %@",
        "niedziałające dowiązania: %@":
            "links that do not work: %@",
        "Czytanie zostało przerwane, więc ta lista może być niepełna.":
            "Reading was interrupted, so this list may be incomplete.",
        "%@ w projekcie %@":
            "%@ in the project %@",
        "Nie umiem odczytać pluginów Codex, więc ich skilli tu nie ma.":
            "I cannot read Codex's plugins, so their skills are not here.",
        "Pozycje Codex, których nie udało mi się odczytać: %@":
            "Codex items I could not read: %@",
        "Pokazuję skille Claude Code, Codex, Gemini CLI, Cursor i z folderu wspólnego. Cursor czyta też foldery Claude Code i Codex.":
            "I show the skills of Claude Code, Codex, Gemini CLI, Cursor and the shared folder. Cursor also reads the folders of Claude Code and Codex.",
        "Czy jest nowsza wersja, sprawdzę dopiero, gdy naciśniesz przycisk.":
            "I will check for a newer version only when you press the button.",
        "Skille z projektów zostawiam bez aktualizacji, bo to zmieniłoby pliki projektu.":
            "I leave skills of projects without updates, because that would change the project's files.",
        "Nie wiem, skąd wziąć nowszą wersję, więc aktualizacji nie proponuję.":
            "I do not know where to get a newer version, so I offer no update.",
        "Aktualizacja mogłaby zastąpić te zmiany, więc jej nie proponuję.":
            "An update could replace these changes, so I do not offer one.",
        "Bez pewności, że nic się w nim nie zmieniło, aktualizacji nie proponuję.":
            "I cannot be sure that nothing in it has changed, so I offer no update.",
        "Skills CLI trzyma go poza folderem wspólnym, a takich jeszcze nie aktualizuję.":
            "The Skills CLI keeps it outside the shared folder, and I do not update such skills yet.",
        "Agenci mają pod tą nazwą jeszcze inny folder albo dowiązanie, które Skills CLI mogłoby usunąć lub zastąpić, więc aktualizacji nie proponuję.":
            "Agents have another folder or a link under this name, which the Skills CLI could delete or replace, so I offer no update.",
        "Ostatniej aktualizacji już nie cofnę, bo nie mam kopii sprzed niej.":
            "I can no longer undo the last update, because I have no copy from before it.",
        "Ostatniej aktualizacji nie cofnę, bo kopia sprzed niej jest uszkodzona.":
            "I will not undo the last update, because the copy from before it is damaged.",
        "Ostatniej aktualizacji nie cofnę, bo po niej te pliki jeszcze się zmieniły.":
            "I will not undo the last update, because these files changed again after it.",
        "Tej wcześniejszej aktualizacji nie cofnę, bo po niej była już następna zmiana.":
            "I will not undo that earlier update, because another change came after it.",
        "Ostatniej aktualizacji nie cofnę, bo od tamtej pory zmieniły się uprawnienia do tych plików.":
            "I will not undo the last update, because the permissions of these files have changed since.",
        "Ostatniej aktualizacji nie umiem teraz cofnąć.":
            "I cannot undo the last update right now.",
        "Ostatniej aktualizacji nie cofnę, bo nie wiem, co po sobie zostawiła.":
            "I will not undo the last update, because I do not know what it left behind.",
        "Aktualizacji skilli z folderów Gemini CLI i Cursor jeszcze nie sprawdziłam, więc jej nie proponuję.":
            "I have not yet checked updates of skills in the folders of Gemini CLI and Cursor, so I offer none.",
        "Katalog ze skillami":
            "Folder with skills",
        "Nie znalazłam tego katalogu.":
            "I did not find this folder.",
        "Ten katalog prowadzi do lokalizacji chronionej, więc go nie przeczytam.":
            "This folder leads into a protected location, so I will not read it.",
        "Pod tą nazwą są tu dwa skille i nie umiem wskazać jednego, więc nie proponuję aktualizacji.":
            "Two skills carry this name here and I cannot point to one of them, so I offer no update.",
        "Brakuje": "Missing",
        "Po ostatniej aktualizacji brakuje tego skilla albo jego części. Mogę przywrócić wersję sprzed niej.":
            "After the last update this skill or a part of it is missing. I can put back the version from before it.",
    ]
}
