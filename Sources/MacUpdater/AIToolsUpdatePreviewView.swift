import MacUpdaterCore
import SwiftUI

/// What an update would change, with the consents it needs. Without anything to run it only closes.
struct AIToolsUpdatePreviewView: View {
    let preview: AIToolsUpdatePreview
    let store: AIToolsUpdateStore

    var body: some View {
        if preview.hasPlans {
            WegaConfirmationSheet(
                title: AIToolsUpdateText.title(preview),
                explanation: AIToolsUpdateText.explanation,
                confirmTitle: AIToolsUpdateText.confirmTitle(preview),
                role: .standard,
                isConfirmEnabled: !preview.agreedPlans.isEmpty,
                onCancel: { store.close() },
                onConfirm: { store.confirm() },
                content: { AIToolsUpdateScroll { entries } }
            )
        } else {
            AIToolsUpdatePanel(title: AIToolsUpdateText.title(preview), message: nil) {
                entries
            } buttons: {
                Button(tr("Zamknij")) { store.close() }
                    .buttonStyle(WegaSecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private var entries: some View {
        VStack(spacing: 0) {
            ForEach(preview.entries) { entry in
                self.entry(entry)
                if entry.id != preview.entries.last?.id { Divider().opacity(0.3) }
            }
        }
    }

    private func entry(_ entry: AIToolsUpdatePreview.Entry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AIToolsUpdateText.plain(entry.plugin.name))
                .font(.wega(.body, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let obstacle = AIToolsUpdateText.obstacle(entry.finding) { AIToolsUpdateSentence(obstacle) }
            if case .planned(let plan, _) = entry.finding {
                planned(plan)
                consents(entry.neededConsents)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func planned(_ plan: AIToolsOperationPlan) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
            ForEach(AIToolsUpdateText.rows(for: plan), id: \.label) { row in
                GridRow {
                    Text(row.label).foregroundStyle(.secondary)
                    Text(row.value).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.wega(.callout))
        if let note = AIToolsUpdateText.orderNote(for: plan) { AIToolsUpdateSentence(note) }
        changes(plan.changes)
    }

    @ViewBuilder private func changes(_ changes: AIToolsContentChanges) -> some View {
        if !changes.isComplete {
            WegaCallout(.warning, title: AIToolsUpdateText.unverifiedTitle,
                        message: AIToolsUpdateText.unverifiedMessage(changes))
        }
        let groups = AIToolsUpdateText.changeGroups(changes)
        if groups.isEmpty, changes.isComplete { AIToolsUpdateSentence(AIToolsUpdateText.noChanges) }
        ForEach(groups, id: \.title) { group in
            if let warning = group.warning {
                WegaCallout(.warning, title: group.title, message: warning, detail: { names(group) }, actions: { EmptyView() })
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.title).font(.wega(.callout, weight: .medium))
                    names(group)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func names(_ group: AIToolsUpdateChangeGroup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(group.names.enumerated()), id: \.offset) { _, name in
                Text(verbatim: name)
                    .font(.wega(.footnote, monospaced: true))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if group.hidden > 0 {
                Text(AIToolsUpdateText.hidden(group.hidden)).font(.wega(.footnote)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func consents(_ needed: [AIToolsUpdateConsent]) -> some View {
        ForEach(Array(needed.enumerated()), id: \.offset) { _, consent in
            Toggle(isOn: Binding(get: { preview.isGiven(consent) }, set: { store.set(consent, given: $0) })) {
                Text(AIToolsUpdateText.consent(consent.kind))
                    .font(.wega(.callout, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(WegaCheckboxToggleStyle(spacing: 8))
        }
        if !needed.isEmpty, preview.entries.count > 1 {
            AIToolsUpdateSentence(AIToolsUpdateText.skippedWithoutConsent)
        }
    }
}
