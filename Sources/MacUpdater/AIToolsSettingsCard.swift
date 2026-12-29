import MacUpdaterCore
import SwiftUI

/// The Settings card for the plugins of Claude Code, in the tab „Sprawdzanie i tło”.
///
/// Its switch goes through `AIToolsStore`, not `@AppStorage`: an untouched switch is drawn from
/// detection, and the sentence under it depends on the stored choice and on detection together.
/// Without a store, which the app hands over later, the card draws nothing.
struct AIToolsSettingsCard: View {
    @Environment(AIToolsStore.self) private var store: AIToolsStore?

    var body: some View {
        if let store {
            WegaCard {
                VStack(alignment: .leading, spacing: 0) {
                    WegaCardHeader(
                        icon: "puzzlepiece", title: tr("Narzędzia AI"),
                        caption: tr("Wega czyta pliki Claude Code na tym Macu i porównuje pluginy z zapisanymi katalogami. Niczego nie instaluje i nie aktualizuje.")
                    )

                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(isOn: Self.switchBinding(for: store)) {
                            Text(tr("Sprawdzaj pluginy Claude Code")).font(.wega(.callout))
                        }
                        .toggleStyle(.switch)

                        Divider()

                        Text(Self.sentence(for: store))
                            .font(.wega(.subheadline))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                }
            }
            .onAppear { store.probeAgain() }
        }
    }

    /// Moving the switch is the store's business alone: it stores the choice and acts on it.
    static func switchBinding(for store: AIToolsStore) -> Binding<Bool> {
        Binding(get: { store.isSwitchOn }, set: { store.setSwitch($0) })
    }

    /// A stored „off” decides first, also when Claude Code is missing: the store then ends in
    /// „not found” in every switch state, but the user has said no.
    static func sentence(for store: AIToolsStore) -> String {
        if store.setting == false {
            return tr("Nie sprawdzam pluginów Claude Code i nie wliczam ich do liczników.")
        }
        guard store.isClaudeCodeFound else {
            return tr("Nie znalazłam Claude Code na tym Macu. Gdy się pojawi, zacznę sprawdzać jego pluginy.")
        }
        return tr("Znalazłam Claude Code. Sprawdzam pluginy przy każdym sprawdzaniu aktualizacji, także w tle. Katalogi odświeżam tylko wtedy, gdy o to poprosisz.")
    }
}
