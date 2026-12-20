import SwiftUI
import MacUpdaterCore

struct InventorySpaceDetails: View {
    let measurement: InventoryFootprintMeasurement
    @State private var expanded = false

    var body: some View {
        Button(tr("Miejsce zajęte przez aplikacje")) { expanded.toggle() }
            .buttonStyle(.link)
            .popover(isPresented: $expanded) {
                let report = InventorySpaceSummary(sizes: Array(measurement.sizes.values))
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Miejsce zajęte przez aplikacje")).font(.wega(.headline))
                    Text(trf("Odczyt spisu: %@", measurement.readAt.formatted(date: .abbreviated, time: .shortened)))
                    LabeledContent(tr("Zmierzone instalacje"), value: String(report.measured))
                    LabeledContent(tr("W tym tylko pakiet"), value: String(report.bundleOnly))
                    LabeledContent(tr("Bez pełnego pomiaru"), value: String(report.unavailable))
                    Divider()
                    LabeledContent(tr("Łącznie w spisie"), value: bytes(report.totalBytes))
                    LabeledContent(tr("W tym pamięć podręczna"), value: bytes(report.cacheBytes))
                    LabeledContent(tr("W tym dane użytkownika"), value: bytes(report.dataBytes))
                    Text(tr("Sumuję pełne pomiary z całego spisu. Zajęte miejsce nie oznacza miejsca do odzyskania."))
                        .font(.wega(.footnote)).foregroundStyle(.secondary)
                }
                .frame(width: 320)
                .padding()
            }
    }

    private func bytes(_ value: Int64?) -> String {
        guard let value else { return tr("rozmiar nieznany") }
        return ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}
