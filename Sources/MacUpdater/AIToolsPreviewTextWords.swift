import MacUpdaterCore

enum AIToolsPreviewPart: Hashable { case author, files }

enum AIToolsPreviewTextState: Equatable {
    case reading
    case read(AIToolsPreviewText)
    case unavailable
}

/// What the preview says about the author's words and the changed lines. A gap always has its own
/// sentence, so it cannot be taken for "nothing changes".
enum AIToolsPreviewTextWords {
    static var title: (author: String, files: String) { (tr("Co pisze autor"), tr("Co się zmienia w plikach")) }

    static var reading: String { tr("Czytam…") }

    static func authorText(_ state: AIToolsPreviewTextState) -> String? {
        guard case .read(let text) = state, case .described(let words, _, _) = text.release else { return nil }
        return AIToolsUpdateText.visibleLines(words)
    }

    static func authorNotes(_ state: AIToolsPreviewTextState) -> [String] {
        switch state {
        case .reading: return [reading]
        case .unavailable: return [tr("Nie udało mi się pobrać słów autora, więc nie wiem, co pisze o tej aktualizacji.")]
        case .read(let text):
            switch text.release {
            case .described(_, let isCut, let gaps):
                return [
                    tr("To słowa autora, nie moje. Nie sprawdzam, czy są prawdziwe."),
                    gaps.contains(.offeredVersion)
                        ? tr("Nie znalazłam u autora opisu samej nowej wersji. Pokazuję tylko wydania przed nią.") : nil,
                    gaps.contains(.unclearText)
                        ? tr("Autor napisał coś jeszcze, ale nie wiem, którego wydania to dotyczy, więc tego nie pokazuję.") : nil,
                    isCut ? tr("To nie cały opis autora. Jego koniec się nie zmieścił.") : nil,
                ].compactMap(\.self)
            case .notDescribed:
                return [tr("Nie znalazłam u autora opisu wydań między Twoją wersją a nową. To nie znaczy, że nic się nie zmienia.")]
            case .unreadable:
                return [tr("Nie udało mi się odczytać słów autora, więc nie wiem, co pisze o tej aktualizacji.")]
            }
        }
    }

    /// About the list of files as a whole; each file has its own `note(_:)`.
    static func fileNotes(_ state: AIToolsPreviewTextState) -> [String] {
        switch state {
        case .reading: return [reading]
        case .unavailable:
            return [tr("Nie udało mi się odczytać treści zmienionych plików. To nie znaczy, że nic się w nich nie zmienia.")]
        case .read(let text):
            if !text.isComplete {
                return [text.files.isEmpty
                    ? tr("To nie wszystko: nie mam treści zmienionych plików. To nie znaczy, że nic się w nich nie zmienia.")
                    : tr("To nie wszystko: części zmienionych plików tu nie ma. Nie wiem, co się w nich zmienia.")]
            }
            return text.files.isEmpty ? [tr("Nie widzę zmian w treści plików.")] : []
        }
    }

    static func kind(_ kind: AIToolsContentChange.Kind) -> String {
        switch kind {
        case .added: tr("Dodany plik")
        case .changed: tr("Zmieniony plik")
        case .removed: tr("Usunięty plik")
        }
    }

    /// `nil` when every line of the file is shown.
    static func note(_ content: AIToolsFileText.Content) -> String? {
        switch content {
        case .lines(let lines, let isCut):
            if isCut { return tr("To nie wszystkie linie tego pliku. Reszta się nie zmieściła.") }
            return lines.isEmpty ? tr("Nie mam w tym pliku żadnej linii do pokazania.") : nil
        case .notText: return tr("Nie umiem odczytać tego pliku jako tekstu, więc nie pokażę, co się w nim zmienia.")
        case .withheld:
            return tr("Nie pokazuję treści tego pliku, bo mogą w nim być klucze. To, co umiem powiedzieć o jego zmianach, jest na liście wyżej.")
        case .tooLarge: return tr("Ten plik jest dla mnie za duży, więc nie pokażę, co się w nim zmienia.")
        }
    }

    /// `nil` when every line shown as removed or added is one.
    static func keptLinesNote(_ file: AIToolsFileText) -> String? {
        guard file.mayShowKeptLines else { return nil }
        return tr("Nie porównałam tego pliku do końca. Wśród linii usuniętych i dodanych mogą być takie, które się nie zmieniły.")
    }

    static var legend: String { tr("Znak + to linia dodana, a znak − usunięta.") }

    static var hiddenCharacters: String { tr("Niewidoczne znaki pokazuję jako ich kody, na przykład ⟨U+202E⟩.") }

    /// How to read the lines of `files`.
    static func legends(_ files: [AIToolsFileText]) -> [String] {
        let marks = Set(files.flatMap { file -> [AIToolsTextLine.Mark] in
            guard case .lines(let lines, _) = file.content else { return [] }
            return lines.flatMap(\.marks)
        })
        var legends = [legend, hiddenCharacters]
        if marks.contains(.carriageReturn) {
            legends.append(tr("Znak ␍ na końcu linii to CR, czyli koniec linii w stylu Windows."))
        }
        if marks.contains(.missingNewline) {
            legends.append(tr("Znak ⊘ mówi, że za ostatnią linią pliku nie ma znaku końca linii."))
        }
        if marks.contains(.masked) {
            legends.append(tr("Gdzie widzę coś, co wygląda jak znany mi klucz, piszę [secret]. Nie każdy klucz rozpoznam."))
        }
        if marks.contains(.cut) {
            legends.append(tr("Znak … na początku albo końcu linii mówi, że jest za długa i pokazuję tylko jej część."))
        }
        return legends
    }

    static func sign(_ line: AIToolsTextLine) -> String {
        switch line.kind {
        case .added: "+"
        case .removed: "−"
        case .same: " "
        case .gap: "⋯"
        }
    }

    /// Never empty: an empty text has no baseline to stand beside its sign.
    static func shown(_ line: AIToolsTextLine) -> String {
        if line.kind == .gap { return spoken(line) }
        let text = AIToolsUpdateText.visible(line.text)
        return text.isEmpty ? " " : text
    }

    /// The marks of a line are said in words.
    static func spoken(_ line: AIToolsTextLine) -> String {
        let hasEndMark = !line.marks.isDisjoint(with: [.carriageReturn, .missingNewline])
        var text = AIToolsUpdateText.visible(hasEndMark ? String(line.text.unicodeScalars.dropLast()) : line.text)
        if line.marks.contains(.cut) { text = trf("%@ (tylko część długiej linii)", text) }
        if line.marks.contains(.carriageReturn) { text = trf("%@ (na końcu znak CR)", text) }
        if line.marks.contains(.missingNewline) { text = trf("%@ (bez znaku końca linii)", text) }
        return switch line.kind {
        case .added: trf("Dodana linia: %@", text)
        case .removed: trf("Usunięta linia: %@", text)
        case .same: text
        case .gap: tr("Pominięte niezmienione linie")
        }
    }
}
