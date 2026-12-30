import SwiftUI

/// The side panel of a source's page: the chosen row, what its state means and what can be
/// done about it.
struct AIToolsSourceInspector: View {
    let source: AIToolsSource
    let page: AIToolsSourcePage?
    let selection: String?
    /// What came of the last press of the entry's button, when that needs saying.
    let note: (AIToolsSourceAction) -> String?
    let onAction: (AIToolsSourceAction) -> Void

    var body: some View {
        if let entry = page?.groups.lazy.flatMap(\.entries).first(where: { $0.id == selection }) {
            ViewThatFits(in: .vertical) {
                details(entry).fixedSize(horizontal: false, vertical: true)
                ScrollView { details(entry) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
            ContentUnavailableView(AIToolsSourceText.choose, systemImage: AIToolsSourceText.symbol(source))
        }
    }

    private func details(_ entry: AIToolsSourceEntry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(entry.name, systemImage: AIToolsSourceText.symbol(source))
                .font(.wega(.headline))
                .accessibilityAddTraits(.isHeader)
            if let badge = entry.badge { WegaBadge(label: badge.text, variant: badge.variant) }
            Text(entry.explanation)
            if !entry.rows.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(entry.rows.enumerated()), id: \.offset) { _, row in
                        LabeledContent(row.label, value: row.value)
                    }
                }
            }
            let buttons = [entry.action, entry.secondAction].compactMap { action in
                action.flatMap { action in AIToolsSourceText.buttonTitle(action).map { (action: action, title: $0) } }
            }
            if !buttons.isEmpty { Divider() }
            ForEach(Array(buttons.enumerated()), id: \.offset) { _, button in
                let missingEditor = AIToolsEditorOpener().missingEditorReason(for: button.action)
                Button(button.title) { onAction(button.action) }
                    .buttonStyle(WegaSecondaryButtonStyle())
                    .disabled(missingEditor != nil)
                if let note = missingEditor ?? note(button.action) {
                    Text(note)
                        .font(.wega(.caption))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let item = entry.ruledItem { AIToolsRuleMenu(item: item) }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
