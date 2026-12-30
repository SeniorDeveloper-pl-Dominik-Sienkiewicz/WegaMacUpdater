import Foundation
import MacUpdaterCore

/// The words of the models page. `nil` stands for a read that was stopped.
enum AIToolsModelsText {
    static func page(
        _ listing: OllamaModelListing?, space: OllamaModelsSpace, program: AIToolsOllamaProgram = .init()
    ) -> AIToolsSourcePage {
        let programs = programGroups(program)
        switch listing {
        case .listed(let models, let unreadable):
            return listed(models, unreadable: unreadable, space: space, programs: programs)
        case .notRunning:
            return AIToolsSourcePage(
                summary: tr("Ollama nie działa, a ja jej nie uruchamiam"),
                notes: [tr("Pytam tylko pod jednym adresem na tym Macu. Jeśli Ollama działa pod innym adresem, tutaj jej nie zobaczę.")],
                groups: programs)
        case .failed(let failure):
            return AIToolsSourcePage(
                summary: tr("Nie mam listy modeli Ollamy"), notes: [sentence(failure)], groups: programs)
        case nil:
            return AIToolsSourcePage(summary: tr("Przerwałam czytanie listy modeli"), groups: programs)
        }
    }

    private static func listed(
        _ models: [OllamaModel], unreadable: Int, space: OllamaModelsSpace, programs: [AIToolsSourceGroup]
    ) -> AIToolsSourcePage {
        var notes: [String] = []
        if models.isEmpty && unreadable == 0 {
            notes.append(tr("Ollama działa, ale nie ma jeszcze żadnego modelu."))
        }
        if unreadable > 0 {
            notes.append(trf("Pominęłam to, czego nie umiem odczytać na liście Ollamy: %@.", trp("%@ pozycji", unreadable)))
        }
        let canDownload = models.contains(where: \.canBeDownloadedAgain)
        if canDownload {
            notes.append(tr("Nie wiem z góry, czy dla któregoś modelu jest nowsza wersja. Dopiero gdy naciśniesz „Pobierz ponownie…”, pytam rejestr Ollamy o ten tag."))
            notes.append(tr("Żadnego modelu nie uruchamiam i żadnego nie usuwam."))
        }
        notes.append(sentence(space))
        if canDownload, space == .folderUnknown {
            notes.append(tr("Gdy rozmiar pobierania jest znany z góry, nie zaczynam go, bo nie mogę sprawdzić, czy się zmieści."))
        }

        let entries = models
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(entry)
        return AIToolsSourcePage(
            summary: models.isEmpty && unreadable > 0
                ? tr("Nie mam pełnej listy modeli")
                : trp("%@ modeli", models.count),
            notes: notes,
            groups: programs + (entries.isEmpty ? [] : [AIToolsSourceGroup(id: "models", title: tr("Modele"), entries: entries)]))
    }

    // MARK: - Ollama itself

    private static func programGroups(_ program: AIToolsOllamaProgram) -> [AIToolsSourceGroup] {
        var entries = program.packages.map(entry)
        if case .answers(let version) = program.answer {
            entries.insert(serverEntry(version: version, hasPackage: !program.packages.isEmpty), at: 0)
        }
        return entries.isEmpty ? [] : [AIToolsSourceGroup(id: "ollama", title: "Ollama", entries: entries)]
    }

    /// The name of a model has a tag, so these identifiers cannot be one.
    private static func serverEntry(version: String?, hasPackage: Bool) -> AIToolsSourceEntry {
        AIToolsSourceEntry(
            id: "server", name: "Ollama",
            badge: AIToolsSourceBadge(text: tr("Ta działa"), variant: .info), version: version,
            explanation: [
                tr("Ta Ollama odpowiada teraz na tym Macu. Nie sprawdzam tutaj, czy jest nowsza wersja."),
                version == nil ? tr("Nie udało mi się odczytać jej wersji.") : nil,
                hasPackage ? nil : tr("Nie znalazłam jej wśród programów z Homebrew."),
            ].compactMap { $0 }.joined(separator: " "))
    }

    private static func entry(_ package: OllamaPackage) -> AIToolsSourceEntry {
        let owner = switch package.kind {
        case .formula: trf("formuła Homebrew %@", package.name)
        case .cask: trf("cask Homebrew %@", package.name)
        }
        return AIToolsSourceEntry(
            id: package.kind == .formula ? "formula" : "cask", name: "Ollama", detail: owner, version: package.version,
            explanation: [
                tr("Tę kopię aktualizuję w „Aktualizacjach” i tam obowiązują jej reguły."),
                package.version == nil ? tr("Nie udało mi się odczytać jej wersji.") : nil,
            ].compactMap { $0 }.joined(separator: " "),
            action: .showUpdate(key: package.updateKey))
    }

    // MARK: - Models

    private static func entry(_ model: OllamaModel) -> AIToolsSourceEntry {
        let (fullName, tag) = split(model.name)
        let badge = badge(model.kind)
        let size = model.sizeInBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
            ?? tr("rozmiar nieznany")
        let digest = model.digest.map { AIToolsDetailsText.short($0.replacingOccurrences(of: "sha256:", with: "")) }
        // A cloud reference stores only a stub, so its size says nothing about the model.
        let isCloud = model.kind == .cloudReference
        let item = model.canBeDownloadedAgain ? AIToolsItem.model(name: model.name) : nil
        return AIToolsSourceEntry(
            id: model.name,
            name: shownName(fullName) ?? tr("Model bez nazwy do pokazania"),
            detail: [tag, isCloud ? nil : size].compactMap { $0 }.joined(separator: " · "),
            badge: badge,
            explanation: explanation(model.kind),
            rows: [
                AIToolsDetailsRow(label: tr("Rodzaj modelu"), value: badge.text),
                AIToolsDetailsRow(label: tr("Tag modelu"), value: tag ?? tr("Nie ustalono")),
                AIToolsDetailsRow(label: isCloud ? tr("Rozmiar na tym Macu") : tr("Rozmiar"), value: size),
                AIToolsDetailsRow(label: tr("Skrót treści"), value: digest ?? tr("Nie ustalono")),
            ],
            action: item.map { .change(.update($0)) },
            item: item)
    }

    private static func badge(_ kind: OllamaModel.Kind) -> AIToolsSourceBadge {
        switch kind {
        case .local: AIToolsSourceBadge(text: tr("Model na tym Macu"), variant: .neutral)
        case .ownVariant: AIToolsSourceBadge(text: tr("Własny wariant"), variant: .neutral)
        case .cloudReference: AIToolsSourceBadge(text: tr("Model w chmurze"), variant: .info)
        }
    }

    private static func explanation(_ kind: OllamaModel.Kind) -> String {
        switch kind {
        case .local:
            let origin = tr("Ten model leży na tym Macu. Nie ustaliłam, czy pochodzi z biblioteki Ollamy, czy powstał tutaj.")
            return "\(origin) \(tr("Jeśli powstał tutaj, ponowne pobranie może zastąpić go innym modelem o tej samej nazwie."))"
        case .ownVariant(let base):
            let (name, tag) = split(base)
            let origin = shownName(name).map { shown in
                trf("To Twój własny wariant modelu %@.", tag.map { "\(shown):\($0)" } ?? shown)
            } ?? tr("To Twój własny wariant. Nazwy modelu, z którego powstał, nie pokazuję.")
            return "\(origin) \(tr("Nie pobieram go, bo pod tą nazwą mógłby przyjść inny model i zastąpić Twój."))"
        case .cloudReference:
            return tr("Ten model działa w chmurze, a tutaj leży tylko odnośnik do niego, więc nie mam czego pobierać.")
        }
    }

    /// The tag follows the last colon of the last component; an earlier colon is a registry port.
    private static func split(_ name: String) -> (name: String, tag: String?) {
        guard let colon = name.lastIndex(of: ":"), !name[colon...].contains("/") else { return (name, nil) }
        return (String(name[..<colon]), String(name[name.index(after: colon)...]))
    }

    /// Without the registry address; `nil` for a file path, which Ollama may give as a base.
    private static func shownName(_ name: String) -> String? {
        guard let first = name.first, !"/~.".contains(first), !name.contains("\\"), !name.contains("sha256")
        else { return nil }
        var parts = name.split(separator: "/")
        if parts.count > 1, parts[0].contains(".") || parts[0].contains(":") || parts[0] == "localhost" {
            parts.removeFirst()
        }
        return parts.suffix(2).joined(separator: "/")
    }

    private static func sentence(_ space: OllamaModelsSpace) -> String {
        guard space != .folderUnknown else {
            return tr("Nie wiem, gdzie Ollama trzyma modele, więc nie powiem, ile jest na nie miejsca.")
        }
        guard let freeBytes = space.freeBytes else {
            return tr("Nie umiem powiedzieć, ile jest wolnego miejsca na modele.")
        }
        return trf("Na dysku, na którym znalazłam te modele, jest %@ wolnego.",
                   ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file))
    }

    private static func sentence(_ failure: OllamaModelListFailure) -> String {
        switch failure {
        case .addressNotLocal: tr("Ollama jest ustawiona na adres, który nie prowadzi do tego Maca zwykłym HTTP, więc o nic jej nie pytam.")
        case .addressUnknown: tr("Nie udało mi się ustalić, pod jakim adresem działa Ollama, więc o nic jej nie pytam.")
        case .redirected: tr("To, co odpowiada w miejscu Ollamy, odsyła mnie gdzie indziej. Nie idę tam.")
        case .timedOut: tr("Ollama nie odpowiedziała na czas.")
        case .answerTooLarge: tr("Odpowiedź Ollamy jest za duża, więc przestałam ją czytać.")
        case .unexpectedStatus(let code):
            trf("Ollama odpowiedziała kodem %@, którego się nie spodziewałam.", "\(code)")
        case .unreadableAnswer: tr("Nie umiem odczytać odpowiedzi Ollamy.")
        case .connectionFailed: tr("Nie udało mi się połączyć z Ollamą.")
        }
    }
}
