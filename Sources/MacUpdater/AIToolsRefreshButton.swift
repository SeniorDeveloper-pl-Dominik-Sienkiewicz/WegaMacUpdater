import MacUpdaterCore
import SwiftUI

/// The refresh button of one catalog, with the confirmation that stands between a click and the
/// refresh. The catalog card and the details panel draw the same one.
struct AIToolsRefreshButton: View {
    let catalog: AIToolsCatalog
    let control: AIToolsRefreshControl
    let onRefresh: (String) -> Void
    let onStop: () -> Void

    @State private var isConfirming = false

    var body: some View {
        Button(AIToolsCatalogText.buttonTitle(control.action)) {
            if control.action == .stop {
                onStop()
            } else {
                isConfirming = true
            }
        }
        .buttonStyle(WegaSecondaryButtonStyle())
        .disabled(!control.isEnabled)
        .help(control.disabledReason ?? "")
        .accessibilityHint(control.disabledReason ?? "")
        .fixedSize()
        .sheet(isPresented: $isConfirming) { confirmationSheet }
        .wegaAttention(isConfirming)
    }

    var confirmationSheet: some View {
        let confirmation = AIToolsCatalogText.confirmation(for: catalog)
        return WegaConfirmationSheet(
            title: confirmation.title,
            explanation: confirmation.explanation,
            confirmTitle: confirmation.confirmTitle,
            role: .standard,
            onCancel: { isConfirming = false },
            onConfirm: {
                isConfirming = false
                onRefresh(catalog.name)
            },
            content: {
                ForEach(confirmation.rows, id: \.self) { row in
                    Text(row)
                        .font(.wega(.callout))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                    if row != confirmation.rows.last {
                        Divider().opacity(0.3)
                    }
                }
            }
        )
    }
}
