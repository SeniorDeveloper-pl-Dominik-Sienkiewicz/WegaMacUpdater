import SwiftUI

/// The header and lazy rows share boundaries even when the disk reading or row actions are absent.
struct InventoryColumns<Identity: View, Status: View, Version: View, Actions: View>: View {
    let columns: InventoryLayout.Columns
    let showVersion: Bool
    @ViewBuilder let identity: () -> Identity
    @ViewBuilder let status: () -> Status
    @ViewBuilder let version: () -> Version
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: UpdateTableGeometry.spacing) {
            if columns.stacked {
                VStack(alignment: .leading, spacing: 4) {
                    identity()
                    status()
                    if showVersion { version() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                identity().frame(maxWidth: .infinity, alignment: .leading)
                status().frame(width: columns.status, alignment: .leading)
                if showVersion {
                    version().frame(width: columns.version, alignment: .leading)
                }
            }
            VStack(alignment: .trailing, spacing: 4) {
                actions()
            }
            .frame(width: 128, alignment: .trailing)
        }
    }
}
