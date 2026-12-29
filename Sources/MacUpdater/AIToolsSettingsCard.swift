import MacUpdaterCore
import SwiftUI

/// The Settings card for „Narzędzia AI”, in the tab „Sprawdzanie i tło”. Its one switch covers every source.
///
/// Its switch goes through `AIToolsStore`, not `@AppStorage`: an untouched switch is drawn from
/// detection, and the sentence under it depends on the stored choice and on detection together.
/// Without a store, which the app hands over later, the card draws nothing.
struct AIToolsSettingsCard: View {
    @Environment(AIToolsStore.self) private var store: AIToolsStore?
    @Environment(AIToolsSourcesStore.self) private var sources: AIToolsSourcesStore?

    var body: some View {
        if let store {
            WegaCard {
                VStack(alignment: .leading, spacing: 0) {
                    WegaCardHeader(
                        icon: "puzzlepiece", title: tr("Narzędzia AI"),
                        caption: tr("Wega sprawdza pluginy, skille, programy, rozszerzenia, serwery MCP i modele na tym Macu. Bez Twojej zgody niczego nie instaluje i nie aktualizuje.")
                    )

                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(isOn: Self.switchBinding(for: store, sources: sources)) {
                            Text(tr("Sprawdzaj narzędzia AI")).font(.wega(.callout))
                        }
                        .toggleStyle(.switch)

                        Divider()

                        Text(Self.sentence(for: store, sources: sources))
                            .font(.wega(.subheadline))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                }
            }
            .onAppear {
                store.probeAgain()
                sources?.probeAgain()
            }
        }
    }

    /// Moving the switch is the store's business alone: it stores the choice and acts on it.
    static func switchBinding(for store: AIToolsStore, sources: AIToolsSourcesStore? = nil) -> Binding<Bool> {
        guard let sources else { return Binding(get: { store.isSwitchOn }, set: { store.setSwitch($0) }) }
        return Binding(get: { sources.isSwitchOn }, set: { sources.setSwitch($0) })
    }

    /// A stored „off” decides first, also when Claude Code is missing: the store then ends in
    /// „not found” in every switch state, but the user has said no.
    static func sentence(for store: AIToolsStore, sources: AIToolsSourcesStore? = nil) -> String {
        if store.setting == false {
            return tr("Nie sprawdzam narzędzi AI i nie wliczam ich do liczników.")
        }
        guard let sources, !sources.sources.isEmpty, sources.isSectionVisible else { return pluginSentence(for: store) }
        return pluginSentence(for: store) + " " + tr("Pozostałe narzędzia AI czytam dopiero wtedy, gdy otworzysz ich stronę.")
    }

    private static func pluginSentence(for store: AIToolsStore) -> String {
        guard store.isClaudeCodeFound else {
            return tr("Nie znalazłam Claude Code na tym Macu. Gdy się pojawi, zacznę sprawdzać jego pluginy.")
        }
        return tr("Znalazłam Claude Code. Sprawdzam pluginy przy każdym sprawdzaniu aktualizacji, także w tle. Katalogi odświeżam tylko wtedy, gdy o to poprosisz.")
    }
}
