import SwiftUI
import MacUpdaterCore

enum UpdateSortColumn: String, Codable, CaseIterable, Hashable {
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
    @Binding var layout: UpdateColumnLayout
    let onReset: () -> Void
    let onSort: (UpdateSortColumn) -> Void
    @State private var width: CGFloat = 600

    init(column: UpdateSortColumn?, ascending: Bool, layout: Binding<UpdateColumnLayout> = .constant(.init()),
         onReset: @escaping () -> Void = {}, onSort: @escaping (UpdateSortColumn) -> Void) {
        self.column = column
        self.ascending = ascending
        _layout = layout
        self.onReset = onReset
        self.onSort = onSort
    }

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
            Menu {
                Picker(tr("Gęstość"), selection: $layout.density) {
                    ForEach(TableDensity.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Section(tr("Kolumny")) {
                    Toggle(UpdateSortColumn.installed.title, isOn: $layout.showInstalled)
                    Toggle(UpdateSortColumn.source.title, isOn: $layout.showSource)
                }
                Button(tr("Przywróć układ domyślny"), action: onReset)
            } label: {
                Label(tr("Układ tabeli"), systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help(tr("Układ tabeli"))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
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
        .overlay(alignment: .trailing) {
            if target == .name || target == .installed ||
                (target == .available && layout.showSource && width >= UpdateTableGeometry.compactThreshold) {
                ColumnGrip(title: target.title) { layout.adjust(target, by: $0, width: width) }
                    .offset(x: 6)
            }
        }
        .help(target.title)
        .accessibilityLabel(trf("Sortuj: %@", target.title))
        .accessibilityValue(column == target ? tr(ascending ? "Rosnąco" : "Malejąco") : "")
    }
}
