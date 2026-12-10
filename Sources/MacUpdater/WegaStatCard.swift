import SwiftUI

/// One statistic: the value over its label on a full card with a hairline. With an `onTap` it
/// is a button that filters; without one it is a plain counter and not a button.
struct WegaStatCard: View {
    let label:    String
    let value:    Int
    let sublabel: String
    let color:    Color
    let active:   Bool
    let onTap:    (() -> Void)?

    var body: some View {
        if let onTap {
            Button(action: onTap) { card }
                .buttonStyle(.plain)
        } else {
            card.accessibilityElement(children: .ignore)
        }
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: WegaLayout.statCardRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.wega(.title, weight: .bold))
                .foregroundStyle(active ? color : .primary)
            Text(label)
                .font(.wega(.footnote, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.8)
            Text(sublabel)
                .font(.wega(.footnote))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.wegaCardSurface, in: shape)
        .overlay {
            shape.strokeBorder(active ? color.opacity(0.6) : Color.wegaHairline, lineWidth: active ? 1.5 : 1)
        }
        .contentShape(shape)
    }
}
