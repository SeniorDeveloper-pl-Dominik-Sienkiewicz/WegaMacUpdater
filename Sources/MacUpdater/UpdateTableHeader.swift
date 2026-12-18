import SwiftUI
import MacUpdaterCore

enum UpdateSortColumn: CaseIterable, Hashable {
    case name, installed, available, source, rollback

    var title: String {
        switch self {
        case .name: tr("Nazwa")
        case .installed: tr("Zainstalowana")
        case .available: tr("Dostępna")
        case .source: tr("Źródło")
        case .rollback: tr("Cofnięcie")
        }
    }
}

struct UpdateTableHeader: View {
    let column: UpdateSortColumn?
    let ascending: Bool
    let onSort: (UpdateSortColumn) -> Void

    var body: some View {
        UpdateTableColumns {
            QueueColumnPlaceholder()
        } identity: {
            sortButton(.name)
        } installed: {
            sortButton(.installed)
        } available: {
            sortButton(.available)
        } source: {
            sortButton(.source)
        } rollback: {
            sortButton(.rollback)
        } menu: {
            Color.clear.accessibilityHidden(true)
        }
        .padding(.horizontal, WegaLayout.cardPadding)
        .padding(.vertical, 4)
    }

    private func sortButton(_ target: UpdateSortColumn) -> some View {
        Button { onSort(target) } label: {
            HStack(spacing: 2) {
                if target == .rollback {
                    Image(systemName: "shield")
                } else {
                    Text(target.title)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                }
                if column == target {
                    Image(systemName: ascending ? "chevron.up" : "chevron.down")
                        .accessibilityHidden(true)
                }
            }
            .font(.wega(.caption, weight: .semibold))
            .foregroundStyle(column == target ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity, alignment: target == .rollback ? .center : .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(target.title)
        .accessibilityLabel(trf("Sortuj: %@", target.title))
        .accessibilityValue(column == target ? tr(ascending ? "Rosnąco" : "Malejąco") : "")
    }
}
