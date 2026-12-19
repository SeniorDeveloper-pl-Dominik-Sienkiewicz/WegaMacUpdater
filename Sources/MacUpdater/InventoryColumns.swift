import SwiftUI

/// The header and lazy rows share boundaries even when the disk reading or row actions are absent.
struct InventoryColumns<Identity: View, Status: View, Version: View, Actions: View>: View {
    @ViewBuilder let identity: () -> Identity
    @ViewBuilder let status: () -> Status
    @ViewBuilder let version: () -> Version
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: UpdateTableGeometry.spacing) {
            identity().frame(maxWidth: .infinity, alignment: .leading)
            status().frame(width: 156, alignment: .leading)
            version().frame(width: 78, alignment: .leading)
            VStack(alignment: .trailing, spacing: 4) {
                actions()
            }
            .frame(width: 106, alignment: .trailing)
        }
    }
}
