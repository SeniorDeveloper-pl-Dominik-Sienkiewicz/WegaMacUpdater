import SwiftUI

/// What the confirm button does: `.destructive` removes something and is the sheet's one red
/// button; `.standard` is an ordinary step and stays honey.
enum WegaConfirmationRole {
    case destructive
    case standard
}

/// The shared confirmation sheet: a question, a calm explanation, the rows it acts on, an
/// optional danger note, "Anuluj" and one confirm button. Wega speaks calmly here, so the sheet
/// draws no Wega and makes no joke.
struct WegaConfirmationSheet<Content: View>: View {
    let title: String
    let explanation: String
    let confirmTitle: String
    let role: WegaConfirmationRole
    let dangerNote: String?
    let isConfirmEnabled: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void
    let content: Content

    init(
        title: String,
        explanation: String,
        confirmTitle: String,
        role: WegaConfirmationRole,
        dangerNote: String? = nil,
        isConfirmEnabled: Bool = true,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.explanation = explanation
        self.confirmTitle = confirmTitle
        self.role = role
        self.dangerNote = dangerNote
        self.isConfirmEnabled = isConfirmEnabled
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.wega(.title3, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(explanation)
                .font(.wega(.callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            WegaCard { content }
            if let dangerNote {
                note(dangerNote)
            }
            HStack(spacing: 8) {
                Spacer()
                Button(tr("Anuluj"), role: .cancel, action: onCancel)
                    .buttonStyle(WegaSecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                confirmButton
            }
        }
        .padding(18)
        .frame(width: 460)
    }

    private func note(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .accessibilityLabel(tr("Uwaga"))
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.wega(.callout))
        .foregroundStyle(Color.wegaDanger)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.wegaDanger.opacity(0.1), in: RoundedRectangle(cornerRadius: WegaLayout.rowRadius))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var confirmButton: some View {
        switch role {
        case .destructive:
            Button(confirmTitle, role: .destructive, action: onConfirm)
                .buttonStyle(.borderedProminent)
                .tint(Color.wegaDanger)
                .disabled(!isConfirmEnabled)
        case .standard:
            Button(confirmTitle, action: onConfirm)
                .buttonStyle(WegaPrimaryButtonStyle())
                .disabled(!isConfirmEnabled)
        }
    }
}
