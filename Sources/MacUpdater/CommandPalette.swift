import Foundation
import MacUpdaterCore

enum PaletteCommand: Hashable {
    case scan
    case show(SidebarSelection)
    case duplicates

    var title: String {
        switch self {
        case .scan: tr("Sprawdź teraz")
        case .show(.updates(.attention)): tr("Wymaga uwagi")
        case .show(let destination): destination.label
        case .duplicates: tr("Duplikaty aplikacji")
        }
    }

    var symbol: String {
        switch self {
        case .scan: "arrow.clockwise"
        case .show(let destination): destination.systemImage
        case .duplicates: "macwindow.on.rectangle"
        }
    }

    private static let catalog: [(command: Self, keywords: String)] = {
        let screens = SidebarSelection.allCases.filter { $0 == $0.sidebarRow }
        let commands: [Self] = [.scan, .show(.updates(.attention)), .duplicates] + screens.map(Self.show)
        return commands.map { command in
            let polish = LocalizedStrings.withScopedLanguage(.pl) { command.title }
            let english = LocalizedStrings.withScopedLanguage(.en) { command.title }
            let aliases = switch command {
            case .scan: "skan scan"
            case .show(.rollback): "rollback przywróć cofanie"
            case .show(.updates(.attention)): "wymagające uwagi"
            default: ""
            }
            return (command, normalized([polish, english, aliases].joined(separator: " ")))
        }
    }()

    /// A hidden „Narzędzia AI” is left out, whatever the query.
    static func matches(_ query: String, aiToolsVisible: Bool = false) -> [Self] {
        let tokens = normalized(query).split(whereSeparator: \.isWhitespace)
        return catalog.compactMap { entry in
            guard aiToolsVisible || entry.command != .show(.aiTools) else { return nil }
            return tokens.allSatisfy { entry.keywords.contains($0) } ? entry.command : nil
        }
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pl_PL"))
            .replacingOccurrences(of: "ł", with: "l")
    }
}

struct PaletteCursor {
    private let aiToolsVisible: Bool
    var query = "" {
        didSet {
            results = PaletteCommand.matches(query, aiToolsVisible: aiToolsVisible)
            index = 0
        }
    }
    private(set) var results: [PaletteCommand]
    private var index = 0

    init(aiToolsVisible: Bool = false) {
        self.aiToolsVisible = aiToolsVisible
        results = PaletteCommand.matches("", aiToolsVisible: aiToolsVisible)
    }

    var selected: PaletteCommand? { results.isEmpty ? nil : results[index] }

    mutating func move(by offset: Int) {
        guard !results.isEmpty else { return }
        index = (index + results.count + offset % results.count) % results.count
    }
}

struct PaletteAvailability {
    let canStartCheck: Bool
    let reviewPending: Bool
    let cleanupIdle: Bool

    func allows(_ command: PaletteCommand) -> Bool {
        switch command {
        case .scan: canStartCheck && !reviewPending
        case .duplicates: cleanupIdle
        case .show: true
        }
    }
}
