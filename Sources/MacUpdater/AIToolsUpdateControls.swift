import MacUpdaterCore
import SwiftUI

extension AIToolsPlugin {
    /// The plugin whose update may be previewed: its catalog offers something newer, or something
    /// else that cannot be put in order. The preview decides whether it may also run.
    var updateOffer: AIToolsPluginIdentity? {
        guard case .plugin(let identity) = id, evidence.offered != nil else { return nil }
        switch comparison {
        case .newer, .notComparable: return identity
        case .equal, .older, .noData: return nil
        }
    }
}

/// „Aktualizuj…” of one plugin; it opens the preview. Draws nothing for a plugin without an offer.
struct AIToolsUpdateButton: View {
    let plugin: AIToolsPlugin
    let store: AIToolsUpdateStore
    let isCommandFound: Bool

    var body: some View {
        if let identity = plugin.updateOffer {
            Button(tr("Aktualizuj…")) { store.prepare([identity]) }
                .buttonStyle(WegaSecondaryButtonStyle())
                .aiToolsUpdateAvailability(store, isCommandFound: isCommandFound)
        }
    }
}

/// The checkbox of one row. A plugin without an offer keeps the empty place, so the names line up.
struct AIToolsUpdateCheckbox: View {
    let plugin: AIToolsPlugin
    let store: AIToolsUpdateStore

    static let width: CGFloat = 20

    var body: some View {
        Group {
            if let identity = plugin.updateOffer {
                Toggle(isOn: Binding(
                    get: { store.selection.contains(identity) },
                    set: { store.select(identity, $0) }
                )) { EmptyView() }
                    .toggleStyle(WegaCheckboxToggleStyle(spacing: 0))
                    .disabled(store.isOpen)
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
    let store: AIToolsUpdateStore
    let isCommandFound: Bool

    var body: some View {
        let chosen = plugins.compactMap(\.updateOffer).filter(store.selection.contains)
        if !chosen.isEmpty {
            HStack(spacing: 8) {
                Text(trf("Wybrane: %@", trp("%@ pluginów", chosen.count)))
                    .font(.wega(.callout))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button(tr("Aktualizuj wybrane")) { store.prepare(chosen) }
                    .buttonStyle(WegaPrimaryButtonStyle())
                    .aiToolsUpdateAvailability(store, isCommandFound: isCommandFound)
            }
        }
    }
}

private extension View {
    func aiToolsUpdateAvailability(_ store: AIToolsUpdateStore, isCommandFound: Bool) -> some View {
        let reason = isCommandFound ? "" : tr("Nie znalazłam polecenia claude, więc nie zaktualizuję pluginu.")
        return disabled(store.isOpen || !isCommandFound)
            .help(reason)
            .accessibilityHint(reason)
            .fixedSize()
    }
}
