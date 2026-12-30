import MacUpdaterCore
import SwiftUI

extension View {
    /// The one sheet for the preview, the run and the end of a change. Attach it once, to the root of the section.
    func aiToolsChangeSheet(_ store: AIToolsChangeStore) -> some View {
        let isOpen = store.isOpen
        return sheet(isPresented: Binding(get: { store.isOpen }, set: { if !$0 { store.close() } })) {
            AIToolsChangeSheet(store: store)
        }
        .wegaAttention(isOpen)
    }
}

struct AIToolsChangeSheet: View {
    let store: AIToolsChangeStore

    private let announcer: any AccessibilityAnnouncing = LiveAccessibilityAnnouncer()

    init(store: AIToolsChangeStore) {
        self.store = store
    }

    var body: some View {
        Group {
            switch store.phase {
            case .idle: EmptyView()
            case .preparing: preparing
            case .preview(let preview): AIToolsChangePreviewView(preview: preview, store: store)
            case .running(let plan, let step, let isStopping): running(plan, step, isStopping: isStopping)
            case .ended(let result): AIToolsChangeResultView(result: result, onClose: { store.close() })
            }
        }
        .interactiveDismissDisabled(isRunning)
        .onChange(of: isRunning) { _, runs in
            if !runs, case .ended(let result) = store.phase {
                announcer.announce(AIToolsChangeRunText.announcement(result))
            }
        }
    }

    /// Escape is pressed to leave a sheet, so it stops a change only where stopping leaves everything whole.
    static func escapeStops(_ plan: AIToolsChangePlan, at step: AIToolsChangeStep?) -> Bool {
        AIToolsChangeRunText.canStop(plan, at: step) && AIToolsChangeRunText.stopNote(plan, at: step) == nil
    }

    private var isRunning: Bool {
        if case .running = store.phase { true } else { false }
    }

    private var preparing: some View {
        AIToolsUpdatePanel(title: tr("Sprawdzam, co się zmieni…"), message: nil) {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(16)
        } buttons: {
            Button(tr("Anuluj")) { store.close() }
                .buttonStyle(WegaSecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
        }
    }

    private func running(_ plan: AIToolsChangePlan, _ step: AIToolsChangeStep?, isStopping: Bool) -> some View {
        AIToolsUpdatePanel(title: AIToolsChangeRunText.title(plan, at: step, isStopping: isStopping), message: nil) {
            VStack(alignment: .leading, spacing: 8) {
                if let fraction = AIToolsChangeRunText.fraction(step) {
                    ProgressView(value: fraction)
                    AIToolsUpdateSentence(AIToolsChangeRunText.text(step, of: plan))
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        AIToolsUpdateSentence(AIToolsChangeRunText.text(step, of: plan))
                    }
                }
            }
            .monospacedDigit()
            .padding(12)
            .accessibilityElement(children: .combine)
        } note: {
            if let warning = AIToolsChangeText.editWarning(plan) { AIToolsUpdateSentence(warning) }
            if let note = AIToolsChangeRunText.stopNote(plan, at: step) { AIToolsUpdateSentence(note) }
        } buttons: {
            Button(tr("Zatrzymaj")) { store.stop() }
                .buttonStyle(WegaSecondaryButtonStyle())
                .keyboardShortcut(Self.escapeStops(plan, at: step) ? .cancelAction : nil)
                .disabled(isStopping || !AIToolsChangeRunText.canStop(plan, at: step))
        }
    }
}

/// What the change would do, with the consents it needs. Without a plan it only closes.
struct AIToolsChangePreviewView: View {
    let preview: AIToolsChangePreview
    let store: AIToolsChangeStore

    var body: some View {
        AIToolsUpdatePanel(title: AIToolsChangeText.title(preview), message: nil) {
            VStack(alignment: .leading, spacing: 10) {
                if let obstacle = AIToolsChangeText.obstacle(preview) { AIToolsUpdateSentence(obstacle) }
                if let plan = preview.plan { details(plan) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        } note: {
            if let plan = preview.plan { consents(of: plan) }
        } buttons: {
            Button(preview.plan == nil ? tr("Zamknij") : tr("Anuluj")) { store.close() }
                .buttonStyle(WegaSecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
            if let plan = preview.plan {
                Button(AIToolsChangeText.confirmTitle(plan.target)) { store.confirm() }
                    .buttonStyle(WegaPrimaryButtonStyle())
                    .disabled(!preview.isAgreed)
            }
        }
    }

    @ViewBuilder private func details(_ plan: AIToolsChangePlan) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
            ForEach(AIToolsChangeText.rows(for: plan), id: \.label) { row in
                GridRow {
                    Text(row.label).foregroundStyle(.secondary)
                    Text(row.value).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.wega(.callout))
        if let unknown = AIToolsChangeText.unknownNow(plan) { AIToolsUpdateSentence(unknown) }
        if let download = AIToolsChangeText.download(plan.method) { AIToolsUpdateSentence(download) }
        if let unknown = AIToolsChangeText.unknownSpace(plan) { AIToolsUpdateSentence(unknown) }
        if let reach = AIToolsChangeText.reach(plan.item) { AIToolsUpdateSentence(reach) }
        if plan.recovery == nil {
            WegaCallout(.warning, title: tr("Bez drogi powrotnej"), detail: {
                AIToolsUpdateSentence(AIToolsChangeText.wayBack(plan))
            }, actions: { EmptyView() })
        } else {
            AIToolsUpdateSentence(AIToolsChangeText.wayBack(plan))
        }
    }

    @ViewBuilder private func consents(of plan: AIToolsChangePlan) -> some View {
        if let precaution = AIToolsChangeText.precaution(plan) { AIToolsUpdateSentence(precaution) }
        if let warning = AIToolsChangeText.editWarning(plan) { AIToolsUpdateSentence(warning) }
        ForEach(AIToolsChangeConsent.allCases.filter(plan.consents.contains), id: \.self) { consent in
            Toggle(isOn: Binding(
                get: { preview.consents.contains(consent) },
                set: { store.set(consent, given: $0) }
            )) {
                Text(AIToolsChangeText.consent(consent, to: plan))
                    .font(.wega(.callout, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(WegaCheckboxToggleStyle(spacing: 8))
        }
    }
}

struct AIToolsChangeResultView: View {
    let result: AIToolsChangeResult
    let onClose: () -> Void

    var body: some View {
        let badge = AIToolsChangeRunText.badge(result)
        AIToolsUpdatePanel(title: AIToolsChangeText.name(result.plan.item), message: nil) {
            VStack(alignment: .leading, spacing: 8) {
                WegaBadge(label: badge.text, variant: badge.variant).fixedSize()
                AIToolsUpdateSentence(AIToolsChangeRunText.sentence(result))
                if let wayBack = AIToolsChangeRunText.wayBack(result) { AIToolsUpdateSentence(wayBack) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        } note: {
            if let note = result.note { AIToolsUpdateSentence(note.text) }
            if let pin = result.pin { AIToolsChangeHoldOffer(item: result.plan.item, pin: pin) }
        } buttons: {
            Button(tr("Zamknij"), action: onClose)
                .buttonStyle(WegaSecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
        }
    }
}

/// „Trzymaj tę wersję” after an undo. It writes the same rule as the menu of an item, and only on a click.
struct AIToolsChangeHoldOffer: View {
    let item: AIToolsItem
    let pin: AIToolsRuleChoice

    @EnvironmentObject private var scan: ScanStore
    @EnvironmentObject private var policies: UpdatePolicyStore

    var body: some View {
        if let entry = policies.entries[item.key], entry == pin.entry(for: item) {
            AIToolsUpdateSentence(AIToolsRuleText.description(of: entry))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                AIToolsUpdateSentence(AIToolsChangeRunText.holdHint(pin))
                Button(AIToolsChangeRunText.holdTitle) { scan.applyAIToolsRule(pin, to: item) }
                    .buttonStyle(WegaSecondaryButtonStyle())
                    .disabled(scan.updating)
            }
        }
        if let notice = scan.ruleUndo, notice.key == item.key {
            RuleUndoToast(notice: notice, onUndo: { scan.undoRuleChange(id: notice.id) },
                          onClose: { scan.dismissRuleUndo(id: notice.id) })
                .disabled(scan.updating)
        }
    }
}
