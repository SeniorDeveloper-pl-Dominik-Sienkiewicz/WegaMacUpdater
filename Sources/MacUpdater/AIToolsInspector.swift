import SwiftUI
import MacUpdaterCore

/// The side panel of the AI Tools section: the selected plugin's details. What can be done with it is
/// handed in; nothing here installs or switches a plugin.
struct AIToolsInspector<UpdateArea: View, RefreshArea: View>: View {
    private let result: AIToolsCheckResult
    private let isCurrent: Bool
    private let selection: AIToolsPluginID?
    private let now: Date
    private let chip: (AIToolsPlugin) -> AIToolsChip
    private let updateArea: (AIToolsPlugin) -> UpdateArea
    private let refreshArea: (AIToolsCatalog) -> RefreshArea

    /// The chip and the refresh area are handed in, so the panel says what the row and the catalog card say.
    init(result: AIToolsCheckResult, isCurrent: Bool, selection: AIToolsPluginID?, now: Date,
         chip: @escaping (AIToolsPlugin) -> AIToolsChip,
         @ViewBuilder updateArea: @escaping (AIToolsPlugin) -> UpdateArea,
         refreshArea: @escaping (AIToolsCatalog) -> RefreshArea) {
        self.result = result
        self.isCurrent = isCurrent
        self.selection = selection
        self.now = now
        self.chip = chip
        self.updateArea = updateArea
        self.refreshArea = refreshArea
    }

    var body: some View {
        if let plugin = result.plugins.first(where: { $0.id == selection }) {
            ViewThatFits(in: .vertical) {
                details(plugin).fixedSize(horizontal: false, vertical: true)
                ScrollView { details(plugin) }
            }
        } else {
            ContentUnavailableView(tr("Wybierz plugin, żeby zobaczyć szczegóły."), systemImage: "puzzlepiece.extension")
        }
    }

    private func details(_ plugin: AIToolsPlugin) -> some View {
        let catalog = AIToolsDetailsText.catalog(of: plugin, in: result)
        let state = chip(plugin)
        return VStack(alignment: .leading, spacing: 14) {
            Label(plugin.displayName, systemImage: "puzzlepiece.extension")
                .font(.wega(.headline))
                .accessibilityAddTraits(.isHeader)
            WegaBadge(label: state.text, variant: state.variant)
            Text(AIToolsDetailsText.sentence(for: plugin, result: result, isCurrent: isCurrent, now: now))
            rows(AIToolsDetailsText.rows(for: plugin, catalog: catalog, checkedAt: result.checkedAt, now: now))
            Divider()
            Text(tr("Co zawiera"))
                .font(.wega(.headline))
                .accessibilityAddTraits(.isHeader)
            rows(AIToolsDetailsText.contents(plugin.contents))
            Divider()
            updateArea(plugin)
            if let catalog {
                refreshArea(catalog)
            }
        }
        .buttonStyle(WegaSecondaryButtonStyle())
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ rows: [AIToolsDetailsRow]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows, id: \.label) { row in
                LabeledContent(row.label, value: row.value)
            }
        }
    }
}
