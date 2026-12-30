import MacUpdaterCore

/// What the preview of one change says. Names come from other programs, so they pass `name(_:)`.
enum AIToolsChangeText {
    /// What the user asked for. A model is only downloaded again: nobody knows whether anything newer waits.
    enum Request {
        case update, download, undo

        init(_ target: AIToolsChangeTarget) {
            self = switch target {
            case .update(.model): .download
            case .update: .update
            case .undo: .undo
            }
        }
    }

    // MARK: - The sheet

    static func title(_ preview: AIToolsChangePreview) -> String {
        let request = Request(preview.request.target)
        guard let name = preview.item.map(name) else {
            return preview.plan == nil ? tr("Nie cofnę tej aktualizacji") : tr("Cofnąć tę aktualizację?")
        }
        return switch (request, preview.plan == nil) {
        case (.update, false): trf("Zaktualizować %@?", name)
        case (.update, true): trf("Nie zaktualizuję %@", name)
        case (.download, false): trf("Pobrać ponownie %@?", name)
        case (.download, true): trf("Nie pobiorę ponownie %@", name)
        case (.undo, false): trf("Cofnąć aktualizację %@?", name)
        case (.undo, true): trf("Nie cofnę aktualizacji %@", name)
        }
    }

    static func confirmTitle(_ target: AIToolsChangeTarget) -> String {
        switch Request(target) {
        case .update: tr("Aktualizuj")
        case .download: tr("Pobierz ponownie")
        case .undo: tr("Cofnij aktualizację")
        }
    }

    /// Without the address of a registry, which the name of a model can begin with.
    static func name(_ item: AIToolsItem) -> String {
        let name = AIToolsRuleText.name(of: item)
        guard case .model = item else { return AIToolsUpdateText.plain(name) }
        var parts = name.split(separator: "/")
        if parts.count > 1, parts[0].contains(where: ".:".contains) || parts[0] == "localhost" { parts.removeFirst() }
        return AIToolsUpdateText.plain(parts.joined(separator: "/"))
    }

    // MARK: - The plan

    static func rows(for plan: AIToolsChangePlan) -> [AIToolsDetailsRow] {
        [
            AIToolsDetailsRow(label: tr("Co to jest"), value: AIToolsRuleText.source(plan.item.key)),
            AIToolsDetailsRow(label: tr("Masz teraz"), value: installed(plan)),
            AIToolsDetailsRow(label: tr("Po zmianie"), value: candidate(plan) ?? tr("nie wiem, co przyjdzie")),
        ]
    }

    static func installed(_ plan: AIToolsChangePlan) -> String {
        label(plan.installed, beside: plan.candidate) ?? tr("Nie ustalono")
    }

    /// `nil` when nobody can tell in advance what comes.
    static func candidate(_ plan: AIToolsChangePlan) -> String? {
        plan.candidate.map { label($0, beside: plan.installed) ?? tr("Nie ustalono") }
    }

    /// The revision stands beside a version only where the version alone would not show the difference.
    private static func label(_ state: AIToolsChangeState, beside other: AIToolsChangeState?) -> String? {
        let revision = state.revision.map(AIToolsDetailsText.short)
        guard let version = state.version else { return revision }
        guard let revision, let other, other.version == nil || other.version == version else { return version }
        return "\(version) (\(revision))"
    }

    /// Whom the change concerns beside the item itself.
    static func reach(_ item: AIToolsItem) -> String? {
        switch item {
        case .skill(_, agent: nil):
            tr("Ten skill leży we wspólnym folderze. Zmiana obejmie każdego agenta, który z niego korzysta.")
        case .skill:
            tr("Zmiana obejmie też innych agentów, jeśli korzystają z tego samego folderu.")
        case .uvTool:
            tr("Zmiana obejmie wszystkie programy, które korzystają z tego narzędzia, także serwery MCP. Razem z nim mogą się zmienić pakiety, których używa.")
        case .model:
            tr("Zmiana obejmie wszystkie programy, które korzystają z tego modelu.")
        case .plugin, .agentCLI, .mcpServer, .editorExtension, .geminiExtension:
            nil
        }
    }

    /// The Skills CLI replaces the folder after a download, and an edit made meanwhile is in no copy.
    static func editWarning(_ plan: AIToolsChangePlan) -> String? {
        guard plan.method == .skillsCLI else { return nil }
        return tr("Nie zmieniaj plików tego skilla, dopóki aktualizacja się nie skończy. Takie zmiany by przepadły.")
    }

    /// Before an undo of an update that left nobody knows what; `nil` for any other change.
    static func unknownNow(_ plan: AIToolsChangePlan) -> String? {
        guard plan.method == .restore, plan.installed == AIToolsChangeState() else { return nil }
        return tr("Nie wiem dokładnie, co tu teraz jest. Przywrócę wersję sprzed aktualizacji.")
    }

    /// What Ollama does and what nobody can tell in advance; `nil` for another way of changing.
    static func download(_ method: AIToolsChangeMethod) -> String? {
        switch method {
        case .ollama:
            tr("Ollama pobierze ten model jeszcze raz pod tym samym tagiem. Nikt nie powie z góry, ile to danych. Ja nie ładuję modelu do pamięci i niczego nie usuwam.")
        case .skillsCLI, .git, .uv, .restore:
            nil
        }
    }

    /// A download of unknown size cannot be held against the free space.
    static func unknownSpace(_ plan: AIToolsChangePlan) -> String? {
        guard plan.consents.contains(.unknownTransferSize) else { return nil }
        return tr("Nie sprawdzam też, czy starczy miejsca, bo nie wiem, ile będzie danych.")
    }

    /// Whether the change can be taken back. Only a plan that names what to copy may promise it.
    static func wayBack(_ plan: AIToolsChangePlan) -> String {
        if plan.recovery != nil {
            return tr("Najpierw odłożę kopię tego, co masz teraz. Przez 7 dni będzie można do niej wrócić, o ile nic innego tego nie zmieni. Potem już nie.")
        }
        if plan.method == .ollama {
            return tr("Nie umiem tego cofnąć. Poprzednich danych modelu może nie dać się odzyskać, a jeśli pod tym tagiem jest Twój własny model, nowy może go zastąpić.")
        }
        return tr("Nie umiem tego cofnąć. Do tego, co masz teraz, nie będzie powrotu.")
    }

    /// What to know before agreeing to content that Wega did not check; `nil` where no such consent is asked.
    static func precaution(_ plan: AIToolsChangePlan) -> String? {
        guard plan.consents.contains(.uncheckedContent) else { return nil }
        return switch plan.item {
        case .skill:
            tr("Skill to instrukcje i skrypty, których słuchają Twoi agenci. Nowych nie sprawdzam.")
        case .uvTool:
            tr("Nowych pakietów nie sprawdzam, a przy instalacji mogą uruchomić własny kod. Zamknij najpierw programy, które korzystają z tego narzędzia. Polecenie z nowej wersji może zastąpić plik o tej samej nazwie w folderze poleceń uv. Przerwanie w trakcie wymiany może zepsuć to narzędzie.")
        case .model, .plugin, .agentCLI, .mcpServer, .editorExtension, .geminiExtension:
            nil
        }
    }

    static func consent(_ consent: AIToolsChangeConsent, to plan: AIToolsChangePlan) -> String {
        switch (consent, plan.item) {
        case (.uncheckedContent, .skill): tr("Zgadzam się na nowe instrukcje i skrypty, których Wega nie sprawdza")
        case (.uncheckedContent, .uvTool): tr("Zgadzam się na nowe wersje narzędzia i jego pakietów, których Wega nie sprawdza")
        case (.uncheckedContent, _): tr("Zgadzam się na nową zawartość, chociaż nie widać jej przed instalacją")
        case (.unknownTransferSize, _): tr("Zgadzam się na pobieranie, chociaż nie wiadomo, ile to danych")
        }
    }

    // MARK: - Why nothing changes

    /// Only a model is postponed here, and its disk is unknown when its folder is.
    private static func postponement(_ reason: PostponeReason) -> String {
        reason == .diskSpaceUnknown
            ? tr("Nie wiem, gdzie Ollama trzyma modele albo ile jest tam miejsca, więc nie zaczynam.")
            : reason.localizedMessage
    }

    /// Why there is nothing to confirm; `nil` for a plan.
    static func obstacle(_ preview: AIToolsChangePreview) -> String? {
        switch preview.finding {
        case .ready: nil
        case .blocked(let block): text(block)
        case .nothingToUpdate:
            switch Request(preview.request.target) {
            case .update, .download: tr("Nie ma teraz czego zmieniać. Masz to, co podaje źródło, albo coś nowszego.")
            case .undo: tr("Nie ma teraz czego cofać.")
            }
        }
    }

    static func text(_ block: AIToolsChangeBlock) -> String {
        switch block {
        case .itemMissing:
            tr("Nie widzę już na tym Macu tego, co miałam zmienić.")
        case .unreadable:
            tr("Nie udało mi się teraz odczytać, co jest zainstalowane, więc niczego nie ruszam. Spróbuj jeszcze raz.")
        case .notSupported:
            tr("Nie umiem tego zmienić, więc zostawiam to tak, jak jest.")
        case .heldByRule:
            tr("Masz zapisaną regułę, która nie dopuszcza tej aktualizacji. Zmienisz ją w „Regułach aktualizacji”.")
        case .toolMissing:
            tr("Nie znalazłam programu, którym robi się tę zmianę, więc jej nie zacznę.")
        case .toolVersionUnchecked:
            tr("Program, którym robi się tę zmianę, ma wersję, której jeszcze nie sprawdziłam. Wolę niczego nie zepsuć.")
        case .localChanges:
            tr("W tym folderze są pliki zmienione albo dodane na tym Macu, może też takie, które Git pomija. Nowa wersja mogłaby je zastąpić, więc ich nie ruszam.")
        case .noBasis(let reason):
            "\(tr("Nie umiem potwierdzić, że nikt nie zmieniał tego skilla, więc go nie zastąpię.")) \(AIToolsSkillsText.words(for: .noBasis(reason), of: nil))"
        case .recordUnreadable:
            tr("Nie umiem odczytać zapisu, skąd pochodzi ten skill, więc go nie zmieniam.")
        case .noTrackedBranch:
            tr("To repozytorium Git nie ma ustawione, skąd brać nowe zmiany. Ustawisz to w Gicie.")
        case .diverged:
            tr("W Twoim repozytorium i w jego źródle są różne zmiany. Nie łączę ich za Ciebie, zrobisz to w Gicie.")
        case .repositoryShared:
            tr("To repozytorium obejmuje więcej niż sam ten skill, na przykład inne pliki projektu, więc nie zmienię go całego. Zaktualizujesz je w Gicie.")
        case .repositoryHooks:
            tr("To repozytorium ma własne skrypty albo ustawienia, których skutków nie znam, więc go nie zmieniam. Zaktualizujesz je w Gicie.")
        case .offline:
            tr("Nie mam połączenia ze źródłem. Sprawdź sieć i spróbuj jeszcze raz.")
        case .accessDenied:
            tr("Źródło jest prywatne albo już go nie ma, a z zewnątrz tego nie rozróżnię. Nie używam zapisanych haseł ani kluczy SSH.")
        case .sourceGone:
            tr("Nie znajduję tego w źródle. Mogło stamtąd zniknąć albo nigdy go tam nie było, na przykład gdy powstało na tym Macu.")
        case .serverNotRunning:
            tr("Ollama nie działa, a ja jej nie uruchamiam. Włącz ją i spróbuj jeszcze raz.")
        case .cloudModel:
            tr("Ten model działa w chmurze, a tutaj leży tylko odnośnik do niego, więc nie mam czego pobierać.")
        case .ownVariant:
            tr("To Twój własny wariant modelu. Pod tą nazwą mógłby przyjść inny model i go zastąpić, więc go nie pobieram.")
        case .postponed(let reasons):
            ([tr("Odkładam pobieranie.")] + reasons.map(postponement)).joined(separator: " ")
        case .copyTooLarge, .noSpaceForCopy, .copyNotVerified:
            withoutCopy(block)
        case .copyGone, .copyDamaged, .resultUnknown, .editedLater, .newerOperation, .permissionsChanged:
            withoutUndo(block)
        }
    }

    private static func withoutUndo(_ block: AIToolsChangeBlock) -> String {
        switch block {
        case .copyDamaged:
            tr("Kopia tego, co było przedtem, jest uszkodzona, więc jej nie przywrócę.")
        case .resultUnknown:
            tr("Nie wiem, co zostawiła tamta aktualizacja, więc nie odróżnię od niej Twoich późniejszych zmian. Niczego nie ruszam.")
        case .editedLater:
            tr("Po tamtej aktualizacji te pliki jeszcze się zmieniły. Cofnięcie usunęłoby te zmiany, więc ich nie ruszam.")
        case .newerOperation:
            tr("Po tamtej aktualizacji była już następna zmiana. Cofnąć mogę tylko ostatnią.")
        case .permissionsChanged:
            tr("Od tamtej aktualizacji zmieniły się uprawnienia do tych plików, więc nie przywracam kopii.")
        default:
            tr("Nie mam już kopii tego, co było przedtem. Trzymam ją tylko przez 7 dni.")
        }
    }

    private static func withoutCopy(_ block: AIToolsChangeBlock) -> String {
        if block == .copyTooLarge { return tr("To, co masz teraz, jest za duże, żebym odłożyła kopię. Bez niej nie zaczynam.") }
        if block == .noSpaceForCopy {
            return tr("Na dysku brakuje miejsca na kopię tego, co masz teraz. Zwolnij trochę i spróbuj jeszcze raz.")
        }
        return tr("Nie umiem potwierdzić, że odłożona kopia jest taka sama jak oryginał. Bez niej nie zaczynam.")
    }
}
