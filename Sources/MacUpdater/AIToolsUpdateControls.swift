import MacUpdaterCore
import SwiftUI

extension AIToolsPlugin {
    /// The plugin whose update may be previewed: its catalog offers something newer, or something
    /// else that cannot be put in order. The preview decides whether it may also run.
    func updateOffer(rules: [String: UpdatePolicyEntry]) -> AIToolsPluginIdentity? {
        guard case .plugin(let identity) = id, evidence.offered != nil, !isUpdateHidden(by: rules) else { return nil }
        switch comparison {
        case .newer, .notComparable: return identity
        case .equal, .older, .noData: return nil
        }
    }
}

/// What the buttons of the plugin page need: the store that updates, the saved rules, and whether
/// the `claude` command is there.
struct AIToolsUpdateAccess {
    let store: AIToolsUpdateStore
    let rules: [String: UpdatePolicyEntry]
    let isCommandFound: Bool
}

/// „Aktualizuj…” of one plugin; it opens the preview. Draws nothing for a plugin without an offer.
struct AIToolsUpdateButton: View {
    let plugin: AIToolsPlugin
    let updates: AIToolsUpdateAccess

    var body: some View {
        if let identity = plugin.updateOffer(rules: updates.rules) {
            Button(tr("Aktualizuj…")) { updates.store.prepare([identity]) }
                .buttonStyle(WegaSecondaryButtonStyle())
                .aiToolsUpdateAvailability(updates)
        }
    }
}

/// The checkbox of one row. A plugin without an offer keeps the empty place, so the names line up.
struct AIToolsUpdateCheckbox: View {
    let plugin: AIToolsPlugin
    let updates: AIToolsUpdateAccess

    static let width: CGFloat = 20

    var body: some View {
        Group {
            if let identity = plugin.updateOffer(rules: updates.rules) {
                Toggle(isOn: Binding(
                    get: { updates.store.selection.contains(identity) },
                    set: { updates.store.select(identity, $0) }
                )) { EmptyView() }
                    .toggleStyle(WegaCheckboxToggleStyle(spacing: 0))
                    // Space on the row ticks it, as on „Aktualizacje”.
                    .focusable(false)
                    .disabled(updates.store.isOpen)
                    .accessibilityLabel(trf("Wybierz %@ do aktualizacji", AIToolsUpdateText.plain(plugin.displayName)))
            } else {
                Color.clear
            }
        }
        .frame(width: Self.width, height: Self.width)
    }
}

/// How many plugins of the list are ticked, and „Aktualizuj wybrane”. Draws nothing without a tick.
struct AIToolsUpdateSelectionBar: View {
    let plugins: [AIToolsPlugin]
    let updates: AIToolsUpdateAccess

    var body: some View {
        let chosen = plugins.compactMap { $0.updateOffer(rules: updates.rules) }.filter(updates.store.selection.contains)
        if !chosen.isEmpty {
            HStack(spacing: 8) {
                Text(trf("Wybrane: %@", trp("%@ pluginów", chosen.count)))
                    .font(.wega(.callout))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button(tr("Aktualizuj wybrane")) { updates.store.prepare(chosen) }
                    .buttonStyle(WegaPrimaryButtonStyle())
                    .aiToolsUpdateAvailability(updates)
            }
        }
    }
}

private extension View {
    func aiToolsUpdateAvailability(_ updates: AIToolsUpdateAccess) -> some View {
        let reason = updates.isCommandFound ? "" : tr("Nie znalazłam polecenia claude, więc nie zaktualizuję pluginu.")
        return disabled(updates.store.isOpen || !updates.isCommandFound)
            .help(reason)
            .accessibilityHint(reason)
            .fixedSize()
    }
}
