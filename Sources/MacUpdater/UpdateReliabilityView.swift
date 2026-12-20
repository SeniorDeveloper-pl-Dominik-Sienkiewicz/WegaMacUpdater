import MacUpdaterCore
import SwiftUI

struct UpdateReliabilityView: View {
    let history: UpdateReliability
    @State private var expanded = false

    var body: some View {
        WegaDisclosure(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Pokazuję wyniki zapisanych pozycji według źródła i nazwy. Błędy obejmują też cofnięcia automatyczne i nadal nieaktualne wersje."))
                    .foregroundStyle(.secondary)
                rows(history.sources)
                Divider()
                rows(history.apps)
            }
            .font(.wega(.subheadline))
        } label: {
            Label(tr("Awaryjność aplikacji i źródeł"), systemImage: "chart.bar")
        }
    }

    private func rows(_ records: [UpdateReliability.Record]) -> some View {
        ForEach(Array(records.enumerated()), id: \.offset) { _, record in
            VStack(alignment: .leading, spacing: 3) {
                Text([record.name, source(record.source)].compactMap { $0 }.joined(separator: " · "))
                    .font(.wega(.body, weight: .semibold))
                Text(trf("Błędy %@ z %@ · bez potwierdzenia %@ · sprawdź wydawcę %@",
                         "\(record.failures)", "\(record.attempts)", "\(record.unconfirmed)", "\(record.review)"))
                if let failure = record.lastFailure {
                    Text(trf("Ostatni błąd %@", failure.formatted(date: .abbreviated, time: .shortened)))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func source(_ kind: String) -> String {
        switch kind {
        case "formula": tr("Narzędzia Homebrew")
        case "cask": tr("Aplikacje Homebrew")
        case "manual": tr("U producenta")
        case "appStore": "Mac App Store"
        default: kind
        }
    }
}
