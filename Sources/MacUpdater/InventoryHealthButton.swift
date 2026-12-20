import SwiftUI
import MacUpdaterCore

struct InventoryHealthButton: View {
    let report: InventoryHealth
    @State private var expanded = false

    var body: some View {
        Button { expanded.toggle() } label: {
            Label(tr("Kondycja spisu"), systemImage: "list.bullet.clipboard")
        }
        .controlSize(.small)
        .popover(isPresented: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Wszystkie instalacje w spisie")).font(.wega(.headline))
                LabeledContent(tr("Sprawdzone i aktualne"), value: String(report.current))
                LabeledContent(tr("Dostępna aktualizacja"), value: String(report.available))
                LabeledContent(tr("Ukryte przez reguły"), value: String(report.excluded))
                LabeledContent(tr("Wymaga sprawdzenia"), value: String(report.attention))
                Divider()
                Text(tr("Ostatnia pełna kontrola niezależnie od statusu")).font(.wega(.headline))
                LabeledContent(tr("Co najmniej 30 dni temu"), value: String(report.overdue))
                LabeledContent(tr("Brak potwierdzonej daty"), value: String(report.unknown))
                Text(tr("Uruchom skan aktualizacji, aby odświeżyć wyniki."))
                    .foregroundStyle(.secondary)
            }
            .font(.wega(.subheadline)).padding().frame(width: 350)
        }
    }
}
