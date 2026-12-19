import SwiftUI
import MacUpdaterCore

extension InventoryView {
    /// What the app list is ordered by: one of the core sort keys, or "Stan", the check state.
    enum Order: Hashable {
        case key(InventorySortKey)
        case status

        /// The columns above the card.
        static let header: [Order] = [.key(.name), .status, .key(.version)]
        /// Every other ordering, in the "Sortuj" menu.
        static let menu: [Order] = [.key(.bundleId), .key(.source), .key(.diskUsage), .key(.diskGrowth), .key(.updateDate)]

        var label: String {
            switch self {
            case .status: tr("Stan")
            case .key(let key):
                switch key {
                case .name:       tr("Nazwa")
                case .version:    tr("Wersja")
                case .bundleId:   "Bundle ID"
                case .source:     tr("Źródło")
                case .diskUsage:  tr("Rozmiar")
                case .diskGrowth: tr("Zmiana")
                case .updateDate: tr("Aktualizacja")
                }
            }
        }

        /// Ordering by size or by its change starts the footprint measurement.
        var measuresDisk: Bool {
            if case .key(let key) = self { key.measuresDisk } else { false }
        }

        var initiallyAscending: Bool {
            if case .key(let key) = self { key.initiallyAscending } else { true }
        }

        func sorted(
            _ apps: [ApplicationInfo], ascending: Bool,
            footprints: [InstallationIdentity: InventoryFootprint],
            changes: [InstallationIdentity: InventoryFootprintChange],
            statuses: [InstallationIdentity: InstallationCheckStatus]
        ) -> [ApplicationInfo] {
            switch self {
            case .status:
                apps.sorted(by: InventoryStatusOrder.comparator(ascending: ascending, statuses: statuses))
            case .key(let key):
                InventorySort.sorted(apps, by: key, ascending: ascending, footprints: footprints, changes: changes)
            }
        }
    }

    /// Nazwa, Stan and Wersja above the card, and "Sortuj" with the rest. Choosing the active
    /// ordering again flips its direction.
    struct SortHeader: View {
        @Binding var layout: InventoryLayout
        let width: CGFloat
        private var order: Order { layout.order }
        private var ascending: Bool { layout.ascending }
        private var menuOptions: [Order] { layout.showVersion ? Order.menu : [.key(.version)] + Order.menu }
        let footprintScope: String

        var body: some View {
            InventoryColumns(columns: layout.columns(width: width), showVersion: layout.showVersion) {
                column(.key(.name))
            } status: {
                resizable(.status, width: layout.columns(width: width).status)
            } version: {
                resizable(.key(.version), width: layout.columns(width: width).version)
            } actions: {
                HStack(spacing: 4) {
                    sortMenu
                    layoutMenu
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 6)
        }

        private var sortMenu: some View {
            Menu {
                ForEach(menuOptions, id: \.self) { option in
                    Button { choose(option) } label: {
                        if option == order {
                            Label(option.label, systemImage: ascending ? "chevron.up" : "chevron.down")
                        } else {
                            Text(option.label)
                        }
                    }
                    .help(option.measuresDisk
                          ? tr("Zmierz zajęte miejsce i posortuj aplikacje od największej.") + " " + footprintScope : "")
                }
            } label: {
                Text(menuOptions.contains(order) ? trf("Sortuj: %@", order.label) : tr("Sortuj"))
                    .font(.wega(.footnote, weight: .semibold))
            }
            .menuStyle(.button)
            .controlSize(.small)
            .lineLimit(1)
            .help(order.label)
        }

        private var layoutMenu: some View {
            Menu {
                Picker(tr("Gęstość"), selection: $layout.density) {
                    ForEach(TableDensity.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Section(tr("Kolumny")) {
                    Toggle(tr("Wersja"), isOn: $layout.showVersion)
                    Toggle("Bundle ID", isOn: $layout.showBundleID)
                }
                Button(tr("Przywróć układ domyślny")) { layout = InventoryLayout() }
            } label: {
                Label(tr("Układ tabeli"), systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(tr("Układ tabeli"))
        }

        @ViewBuilder
        private func resizable(_ option: Order, width span: CGFloat) -> some View {
            if span > 0 {
                column(option)
                    .padding(.leading, 6)
                    .frame(width: span, alignment: .leading)
                    .overlay(alignment: .leading) {
                        ColumnGrip(title: option.label) { delta in
                            layout.resize(option, delta: delta, width: width)
                        }
                        .offset(x: -5)
                    }
            } else {
                column(option)
            }
        }

        private func column(_ option: Order) -> some View {
            Button { choose(option) } label: {
                HStack(spacing: 4) {
                    Text(option.label)
                        .font(.wega(.footnote, weight: .semibold))
                        .foregroundStyle(order == option ? Color.wegaHoney : Color.secondary)
                        .textCase(.uppercase)
                        .tracking(0.6)
                    if order == option {
                        Image(systemName: ascending ? "chevron.up" : "chevron.down")
                            .font(.wega(.caption2))
                            .foregroundStyle(Color.wegaHoney)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(order == option ? .isSelected : [])
        }

        private func choose(_ option: Order) {
            if order == option {
                layout.ascending.toggle()
            } else {
                layout.order = option
                layout.ascending = option.initiallyAscending
            }
        }
    }
}
