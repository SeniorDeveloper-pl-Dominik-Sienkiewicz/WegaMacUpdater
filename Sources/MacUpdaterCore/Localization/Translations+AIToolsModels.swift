import Foundation

/// English for the AI Tools section: Ollama models.
extension Translations {
    static let aiToolsModels: [String: String] = [
        "Ollama nie działa, a ja jej nie uruchamiam": "Ollama isn't running, and I don't start it",
        "Pytam tylko pod jednym adresem na tym Macu. Jeśli Ollama działa pod innym adresem, tutaj jej nie zobaczę.":
            "I only ask at one address on this Mac. If Ollama runs at another address, I won't see it here.",
        "Nie mam listy modeli Ollamy": "I don't have the list of Ollama models",
        "Przerwałam czytanie listy modeli": "I stopped reading the list of models",
        "Ollama działa, ale nie ma jeszcze żadnego modelu.": "Ollama is running, but it has no models yet.",
        "Pominęłam to, czego nie umiem odczytać na liście Ollamy: %@.": "I left out what I can't read in Ollama's list: %@.",
        "Nie wiem z góry, czy dla któregoś modelu jest nowsza wersja. Dopiero gdy naciśniesz „Pobierz ponownie…”, pytam rejestr Ollamy o ten tag.":
            "I don't know in advance whether any model has a newer version. Only when you press “Download again…” do I ask Ollama's registry about that tag.",
        "Żadnego modelu nie uruchamiam i żadnego nie usuwam.": "I don't run any model and I don't delete any.",
        "Nie mam pełnej listy modeli": "I don't have the full list of models",
        "Model bez nazwy do pokazania": "A model with no name to show",
        "Rodzaj modelu": "Kind of model",
        "Tag modelu": "Model tag",
        "Rozmiar na tym Macu": "Size on this Mac",
        "Skrót treści": "Content digest",
        "Model na tym Macu": "Model on this Mac",
        "Własny wariant": "Your own variant",
        "Model w chmurze": "Cloud model",
        "Ten model leży na tym Macu. Nie ustaliłam, czy pochodzi z biblioteki Ollamy, czy powstał tutaj.":
            "This model is on this Mac. I haven't established whether it comes from the Ollama library or was made here.",
        "Jeśli powstał tutaj, ponowne pobranie może zastąpić go innym modelem o tej samej nazwie.":
            "If it was made here, downloading it again may replace it with another model of the same name.",
        "To Twój własny wariant modelu %@.": "This is your own variant of the model %@.",
        "To Twój własny wariant. Nazwy modelu, z którego powstał, nie pokazuję.":
            "This is your own variant. I don't show the name of the model it was made from.",
        "Nie pobieram go, bo pod tą nazwą mógłby przyjść inny model i zastąpić Twój.":
            "I don't download it, because another model could arrive under this name and replace yours.",
        "Ten model działa w chmurze, a tutaj leży tylko odnośnik do niego, więc nie mam czego pobierać.":
            "This model runs in the cloud and only a reference to it is here, so I have nothing to download.",
        "Nie umiem powiedzieć, ile jest wolnego miejsca na modele.": "I can't tell how much free space there is for models.",
        "Na dysku, na którym znalazłam te modele, jest %@ wolnego.": "The disk where I found these models has %@ free.",
        "Nie wiem, gdzie Ollama trzyma modele, więc nie powiem, ile jest na nie miejsca.":
            "I don't know where Ollama keeps its models, so I can't say how much space there is for them.",
        "Gdy rozmiar pobierania jest znany z góry, nie zaczynam go, bo nie mogę sprawdzić, czy się zmieści.":
            "If I know the size of a download in advance, I won't start it, because I can't check whether it fits.",
        "Ta Ollama odpowiada teraz na tym Macu. Nie sprawdzam tutaj, czy jest nowsza wersja.":
            "This Ollama is answering on this Mac now. I don't check here whether there is a newer version.",
        "Nie znalazłam jej wśród programów z Homebrew.": "I didn't find it among the programs from Homebrew.",
        "Ollama jest ustawiona na adres, który nie prowadzi do tego Maca zwykłym HTTP, więc o nic jej nie pytam.":
            "Ollama is set to an address that does not lead to this Mac over plain HTTP, so I ask it nothing.",
        "Nie udało mi się ustalić, pod jakim adresem działa Ollama, więc o nic jej nie pytam.":
            "I couldn't find out at which address Ollama runs, so I ask it nothing.",
        "To, co odpowiada w miejscu Ollamy, odsyła mnie gdzie indziej. Nie idę tam.":
            "What answers in Ollama's place sends me somewhere else. I don't go there.",
        "Ollama nie odpowiedziała na czas.": "Ollama didn't answer in time.",
        "Odpowiedź Ollamy jest za duża, więc przestałam ją czytać.": "Ollama's answer is too large, so I stopped reading it.",
        "Ollama odpowiedziała kodem %@, którego się nie spodziewałam.": "Ollama answered with code %@, which I didn't expect.",
        "Nie umiem odczytać odpowiedzi Ollamy.": "I can't read Ollama's answer.",
        "Nie udało mi się połączyć z Ollamą.": "I couldn't connect to Ollama.",
    ]
}
