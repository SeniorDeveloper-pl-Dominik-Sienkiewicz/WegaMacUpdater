import SwiftUI
import MacUpdaterCore

struct InventoryFootprintControls: View {
    @Binding var order: InventoryView.Order
    @Binding var ascending: Bool
    let measurement: InventoryFootprintMeasurement?
    let measuring: Bool
    let failed: Bool
    let scope: String

    /// Both measured orderings start from the largest.
    private var measuredOrder: Binding<InventoryView.Order> {
        Binding(get: { order }, set: {
            order = $0
            ascending = false
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                HStack(spacing: 6) {
                    WegaPill(label: tr("Rozmiar"), value: InventoryView.Order.key(.diskUsage), selection: measuredOrder)
                    WegaPill(label: tr("Zmiana od pomiaru"), value: InventoryView.Order.key(.diskGrowth), selection: measuredOrder)
                }
                .fixedSize()
                .accessibilityElement(children: .contain)
                .accessibilityLabel(tr("Pomiar miejsca"))
                if failed {
                    Text(tr("Pomiar nie powiódł się. Odśwież spis, aby spróbować ponownie."))
                } else if measuring {
                    ProgressView().controlSize(.small).accessibilityLabel(tr("Obliczanie rozmiarów aplikacji"))
                } else if order == .key(.diskGrowth), let measurement {
                    if let date = measurement.previousDate {
                        Text(trf("Poprzedni pomiar: %@", date.formatted(date: .abbreviated, time: .shortened)))
                    } else {
                        Text(tr("Pierwszy pomiar. Odśwież spis później, aby zobaczyć zmiany."))
                    }
                }
                Spacer(minLength: 0)
            }
            if let measurement, !measuring, !failed { InventorySpaceDetails(measurement: measurement) }
            if order == .key(.diskUsage) { Text(scope) }
            if measurement?.saved == false { Text(tr("Nie udało się zapisać pomiaru na dysku. Jest dostępny w tej sesji.")) }
        }
        .font(.wega(.footnote))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}
