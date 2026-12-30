import MacUpdaterCore
import SwiftUI

/// What an update would change, with the consents it needs. Without anything to run it only closes.
struct AIToolsUpdatePreviewView: View {
    let preview: AIToolsUpdatePreview
    let store: AIToolsUpdateStore

    var body: some View {
        AIToolsUpdatePanel(
            title: AIToolsUpdateText.title(preview),
            message: preview.plans.isEmpty ? nil : AIToolsUpdateText.explanation
        ) {
            entries
        } note: {
            // Outside the scrolling card, so a long list of changes never hides what the button waits for.
            if let onlyPlugin {
                consents(onlyPlugin.points, for: onlyPlugin.plan)
            } else if preview.asksForConsent {
                AIToolsUpdateSentence(AIToolsUpdateText.allConsentsNeeded)
            }
        } buttons: {
            Button(preview.plans.isEmpty ? tr("Zamknij") : tr("Anuluj")) { store.close() }
                .buttonStyle(WegaSecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
            if !preview.plans.isEmpty {
                Button(AIToolsUpdateText.confirmTitle(preview)) { store.confirm() }
                    .buttonStyle(WegaPrimaryButtonStyle())
                    .disabled(!preview.isAgreed)
            }
        }
    }

    private var onlyPlugin: (plan: AIToolsOperationPlan, points: Set<AIToolsConsentPoint>)? {
        guard preview.entries.count == 1, case .planned(let plan, let points) = preview.entries.first?.finding else { return nil }
        return (plan, points)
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
            switch entry.finding {
            case .planned(let plan, let points):
                planned(plan, hasUncheckedEdits: points.contains(.uncheckedEdits))
                if onlyPlugin == nil { consents(points, for: plan) }
            case .onlyAlone:
                Button(tr("Aktualizuj osobno…")) { store.previewAlone(entry.plugin) }
                    .buttonStyle(WegaSecondaryButtonStyle())
            case .refused, .nothingToUpdate, .unreadable:
                EmptyView()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func planned(_ plan: AIToolsOperationPlan, hasUncheckedEdits: Bool) -> some View {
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
        AIToolsPreviewTextView(plan: plan, store: store)
        if hasUncheckedEdits {
            WegaCallout(.warning, title: AIToolsUpdateText.uncheckedEditsTitle, detail: {
                AIToolsUpdateSentence(AIToolsUpdateText.uncheckedEditsMessage)
            }, actions: { EmptyView() })
        }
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

    private func consents(_ points: Set<AIToolsConsentPoint>, for plan: AIToolsOperationPlan) -> some View {
        ForEach(AIToolsConsentPoint.allCases.filter(points.contains), id: \.self) { point in
            Toggle(isOn: Binding(
                get: { preview.isGiven(point, for: plan) },
                set: { store.set(point, for: plan, given: $0) }
            )) {
                Text(AIToolsUpdateText.consent(point, for: plan))
                    .font(.wega(.callout, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(WegaCheckboxToggleStyle(spacing: 8))
        }
    }
}
