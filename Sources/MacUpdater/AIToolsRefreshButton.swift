import MacUpdaterCore
import SwiftUI

/// The refresh button of one catalog, with the confirmation that stands between a click and the
/// refresh. The catalog card and the details panel draw the same one.
struct AIToolsRefreshButton: View {
    let catalog: AIToolsCatalog
    let context: AIToolsRefreshContext
    let now: Date
    let onRefresh: (String) -> Void
    let onStop: () -> Void
    /// When the shown result was checked, for the reason given while it is a previous one.
    var previousResultDate: Date?

    @State private var isConfirming = false

    var body: some View {
        let control = AIToolsCatalogText.control(for: catalog, in: context, now: now)
        let reason = AIToolsCatalogText.disabledReason(
            for: catalog, in: context, previousResultDate: previousResultDate, now: now)
        Button(AIToolsCatalogText.buttonTitle(control.action)) {
            if control.action == .stop {
                onStop()
            } else {
                isConfirming = true
            }
        }
        .buttonStyle(WegaSecondaryButtonStyle())
        .disabled(!control.isEnabled)
        .help(reason ?? "")
        .accessibilityHint(reason ?? "")
        .fixedSize()
        .sheet(isPresented: $isConfirming) { confirmationSheet }
        .wegaAttention(isConfirming)
    }

    private var confirmationSheet: some View {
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
