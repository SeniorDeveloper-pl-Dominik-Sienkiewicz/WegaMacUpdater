import MacUpdaterCore
import SwiftUI

struct UpdateSimulationView: View {
    let simulation: UpdateSimulation
    @State private var expanded = false

    var body: some View {
        WegaDisclosure(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Proponuję osobne grupy w tej kolejności. Symulacja nie zmienia kolejki ani kolejności wykonania. Ocena zmienia się w trakcie sprawdzania podpisów.")).foregroundStyle(.secondary)
                ForEach(simulation.groups, id: \.tier) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title(group.tier)).font(.wega(.headline))
                        ForEach(group.items) { item in
                            let from = item.from ?? "—"
                            let to = item.to ?? "—"
                            Text(verbatim: "\(item.name) · \(from) → \(to)")
                        }
                        ForEach(Array(group.commands.enumerated()), id: \.offset) { _, command in
                            Text("$ \(command.executable) \(command.arguments.joined(separator: " "))")
                                .font(.wega(.footnote, monospaced: true))
                                .textSelection(.enabled)
                        }
                        if group.items.contains(where: { UpdateSimulation.origin(of: $0) == .bundleAndCask }) {
                            Text(tr("Wega dobierze instalację lub przeinstalowanie po sprawdzeniu wpisu Homebrew."))
                        }
                    }
                }
            }
            .font(.wega(.subheadline))
        } label: {
            Label(tr("Symulacja bez instalacji"), systemImage: "list.number")
        }
    }

    private func title(_ tier: UpdateSimulation.Tier) -> String {
        switch tier {
        case .lower: tr("Niższe ryzyko · planowana kopia")
        case .protectedUnknown: tr("Niepełna weryfikacja · planowana kopia")
        case .unknown: tr("Brak potwierdzenia ochrony")
        case .limited: tr("Bez automatycznego cofania")
        case .high: tr("Podwyższone ryzyko · sprawdź przed instalacją")
        }
    }

    static func versionEvidence(_ item: OutdatedItem) -> String {
        switch UpdateSimulation.origin(of: item) {
        case .bundleAndCask: tr("Porównuję wersję z pakietu aplikacji z wersją oferowaną przez Homebrew.")
        case .homebrew: tr("Homebrew podaje pierwszą zainstalowaną wersję z listy i bieżącą wersję pakietu.")
        case .npm: tr("Z zestawienia npm odczytuję wersję zainstalowaną globalnie i wersję latest.")
        case .appStore: tr("Z wyników mas dla App Store odczytuję wersję zainstalowaną i oferowaną.")
        }
    }
}
