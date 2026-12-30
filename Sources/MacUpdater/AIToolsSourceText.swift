import Foundation
import MacUpdaterCore

/// The words and rules the pages of all sources share; what a source found comes from its own page.
enum AIToolsSourceText {
    static var pickerLabel: String { tr("Źródło") }
    static var reading: String { tr("Już czytam…") }
    static var nothingToShow: String { tr("Nie mam tu czego pokazać.") }
    static var choose: String { tr("Wybierz pozycję, żeby zobaczyć szczegóły.") }

    static func title(_ page: AIToolsPage) -> String {
        switch page {
        case .plugins: tr("Pluginy Claude Code")
        case .source(let source): title(source)
        }
    }

    static func title(_ source: AIToolsSource) -> String {
        switch source {
        case .skills: tr("Skille")
        case .agentCLIs: tr("Programy")
        case .codexPlugins: tr("Pluginy Codex")
        case .geminiExtensions: tr("Rozszerzenia Gemini CLI")
        case .editorExtensions: tr("Rozszerzenia")
        case .mcpServers: tr("Serwery MCP")
        case .models: tr("Modele")
        }
    }

    static func symbol(_ source: AIToolsSource) -> String {
        switch source {
        case .skills: "graduationcap"
        case .agentCLIs: "terminal"
        case .codexPlugins: "puzzlepiece.extension"
        case .geminiExtensions: "sparkle"
        case .editorExtensions: "chevron.left.forwardslash.chevron.right"
        case .mcpServers: "server.rack"
        case .models: "cube"
        }
    }

    /// What VoiceOver reads for a row.
    static func spoken(_ entry: AIToolsSourceEntry) -> String {
        [entry.name, entry.detail, entry.badge?.text, entry.version].compactMap { $0 }.joined(separator: ", ")
    }

    /// `nil` when there is nothing to press. The address can come from a file of this Mac, so
    /// anything but a web page gets no button.
    static func buttonTitle(_ action: AIToolsSourceAction) -> String? {
        switch action {
        case .showUpdate: tr("Pokaż aktualizację")
        case .showPlugin: tr("Pokaż plugin")
        case .change(.update(.model)): tr("Pobierz ponownie…")
        case .change(.update): tr("Aktualizuj…")
        case .change(.undo): tr("Cofnij aktualizację…")
        case .openInEditor(let editor, let extensionID):
            AIToolsEditorOpener.address(editor, extensionID: extensionID) == nil
                ? nil : trf("Otwórz w %@", AIToolsEditorText.name(editor))
        case .openPage(let url):
            ["https", "http"].contains(url.scheme?.lowercased()) ? tr("Otwórz stronę") : nil
        }
    }
}

/// What „Aktualizacje” has under a key now.
enum AIToolsUpdateRow: Equatable {
    case shown, hiddenByRule, checking, notChecked, incompleteCheck, none

    @MainActor
    init(key: String, in scan: ScanStore) {
        func isIn(_ items: [OutdatedItem], _ manual: [ManualOutdatedApp]) -> Bool {
            items.contains { $0.key == key } || manual.contains { "m:" + $0.path.path == key }
        }
        self = if isIn(scan.allItems, scan.visibleManual) {
            .shown
        } else if isIn(scan.itemCandidates, scan.manualCandidates) {
            .hiddenByRule
        } else if scan.isRefreshing {
            .checking
        } else if scan.status == .ready {
            .notChecked
        } else {
            scan.lastScanComplete ? .none : .incompleteCheck
        }
    }

    /// Why there is no row to show; `nil` when there is one.
    var reason: String? {
        switch self {
        case .shown: nil
        case .hiddenByRule: tr("Nowsza wersja czeka, ale ukrywa ją Twoja reguła.")
        case .checking: tr("Właśnie sprawdzam aktualizacje. Spróbuj za chwilę.")
        case .notChecked: tr("Jeszcze nie sprawdzałam aktualizacji, więc nie wiem, czy jakaś czeka.")
        case .incompleteCheck: tr("Nie widzę czekającej aktualizacji, ale ostatnie sprawdzanie było niepełne.")
        case .none: tr("Nie ma teraz czekającej aktualizacji.")
        }
    }
}
