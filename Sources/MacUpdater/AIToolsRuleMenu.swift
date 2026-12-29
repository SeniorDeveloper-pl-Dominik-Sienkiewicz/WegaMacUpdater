import SwiftUI
import MacUpdaterCore

/// The rule of one AI item: the menu that writes or removes it, what it does now, whether it
/// still holds, and "Cofnij" for the change just made.
struct AIToolsRuleMenu: View {
    let item: AIToolsItem
    let installed: AIToolsInstalledFacts
    let offered: AIToolsFact?

    @EnvironmentObject private var scan: ScanStore
    @EnvironmentObject private var policies: UpdatePolicyStore

    var body: some View {
        let entry = policies.entries[item.key]
        return VStack(alignment: .leading, spacing: 8) {
            Menu(tr("Reguła aktualizacji")) {
                ForEach(AIToolsRuleChoice.available(for: item, installed: installed, offered: offered), id: \.self) { choice in
                    Button(choice.title) { scan.applyAIToolsRule(choice, to: item) }
                }
                if let entry {
                    Divider()
                    Button(tr("Usuń regułę")) { scan.restoreVisibleUpdates(entry) }
                }
            }
            .fixedSize()
            .disabled(scan.updating)
            if let entry {
                Text(AIToolsRuleText.description(of: entry))
                    .fixedSize(horizontal: false, vertical: true)
                let standing = AIToolsItemRules.standing(of: item, installed: installed, rules: policies.entries)
                if let words = AIToolsRuleText.standing(standing) {
                    Text(words).fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(AIToolsRuleText.automaticUpdatesNote)
                .font(.wega(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let notice = scan.ruleUndo, notice.key == item.key {
                RuleUndoToast(notice: notice, onUndo: { scan.undoRuleChange(id: notice.id) },
                              onClose: { scan.dismissRuleUndo(id: notice.id) })
                    .disabled(scan.updating)
            }
        }
    }
}
