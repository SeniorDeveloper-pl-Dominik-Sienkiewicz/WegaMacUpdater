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
        @Binding var order: Order
        @Binding var ascending: Bool
        let footprintScope: String

        var body: some View {
            InventoryColumns {
                column(.key(.name))
            } status: {
                column(.status)
            } version: {
                column(.key(.version))
            } actions: {
                Menu {
                    ForEach(Order.menu, id: \.self) { option in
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
                    Text(Order.menu.contains(order) ? trf("Sortuj: %@", order.label) : tr("Sortuj"))
                        .font(.wega(.footnote, weight: .semibold))
                }
                .menuStyle(.button)
                .controlSize(.small)
                .lineLimit(1)
                .help(order.label)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 6)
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
            if order == option { ascending.toggle() } else { order = option; ascending = option.initiallyAscending }
        }
    }
}
