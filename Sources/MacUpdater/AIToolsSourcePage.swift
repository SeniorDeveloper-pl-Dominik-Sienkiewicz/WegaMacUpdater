import Foundation
import MacUpdaterCore

/// The sources of „Narzędzia AI” beside the plugins of Claude Code.
enum AIToolsSource: String, CaseIterable, Identifiable, Sendable {
    case skills, agentCLIs, codexPlugins, geminiExtensions, editorExtensions, mcpServers, models

    var id: String { rawValue }
}

/// Reads one source of this Mac. It never throws: a failed read is a page that says so, and it
/// cannot reach the other sources.
protocol AIToolsSourceProviding: Sendable {
    var source: AIToolsSource { get }
    func read() async -> AIToolsSourceReading
}

/// What a read found. The page is made when it is drawn, so its words follow the chosen language.
struct AIToolsSourceReading: Sendable {
    let page: @Sendable () -> AIToolsSourcePage
}

struct AIToolsSourcePage: Equatable, Sendable {
    /// One line for the band, such as the number of items.
    let summary: String
    /// What is true for the whole source, such as a file that could not be read.
    var notes: [String] = []
    let groups: [AIToolsSourceGroup]
}

struct AIToolsSourceGroup: Equatable, Identifiable, Sendable {
    let id: String
    var title: String?
    /// For a long group that is only a catalog of what could be added. It needs a title, which opens it.
    var startsCollapsed = false
    let entries: [AIToolsSourceEntry]
}

struct AIToolsSourceEntry: Equatable, Identifiable, Sendable {
    /// Unique within the page and stable between reads.
    let id: String
    let name: String
    var detail: String?
    var badge: AIToolsSourceBadge?
    var version: String?
    /// The sentence of the details panel: what the state means and why Wega can or cannot update.
    let explanation: String
    var rows: [AIToolsDetailsRow] = []
    var action: AIToolsSourceAction?
    /// Shown under the first one, such as taking back the last update.
    var secondAction: AIToolsSourceAction?
    /// What a saved rule names; `nil` where no rule applies.
    var item: AIToolsItem?

    /// What the rule menu of the details panel is for: something Wega itself can update from here.
    var ruledItem: AIToolsItem? {
        guard case .change(.update(let item)) = action else { return nil }
        return item
    }
}

struct AIToolsSourceBadge: Equatable, Sendable {
    let text: String
    let variant: WegaBadgeVariant
}

enum AIToolsSourceAction: Equatable, Sendable {
    /// Shows the row that „Aktualizacje” already has for this package, by its key.
    case showUpdate(key: String)
    case showPlugin(AIToolsPluginIdentity)
    case openPage(URL)
    /// Opens the extension's page in the editor that has it, by the extension's identifier.
    case openInEditor(AIToolsAgent, extensionID: String)
    /// Opens the preview of one change; nothing changes before the user confirms it there.
    case change(AIToolsChangeTarget)
}
