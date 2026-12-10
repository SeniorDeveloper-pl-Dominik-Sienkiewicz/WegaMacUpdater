import SwiftUI

enum WegaPillAccessibility {
    static func traits(isActive: Bool) -> AccessibilityTraits {
        isActive ? .isSelected : []
    }
}

/// A filter or count chip: selection fill, ink outline and ledge when it is the active one,
/// the card surface with a hairline otherwise. It is a real `Button`, so the keyboard and the
/// button trait stay the system's.
struct WegaPill<Value: Hashable>: View {
    let label: String
    var count: Int?
    let value: Value
    @Binding var selection: Value

    var isActive: Bool { selection == value }

    var body: some View {
        let shape = Capsule()
        Button { selection = value } label: {
            HStack(spacing: 6) {
                Text(label)
                if let count {
                    Text("\(count)").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .font(.wega(.subheadline, weight: isActive ? .semibold : .regular))
            .foregroundStyle(isActive ? Color.wegaInk : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minWidth: WegaLayout.pillHeight, minHeight: WegaLayout.pillHeight)
            .background { surface(shape) }
            .padding(.bottom, WegaLayout.pillLedge)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(WegaPillAccessibility.traits(isActive: isActive))
    }

    @ViewBuilder private func surface(_ shape: Capsule) -> some View {
        if isActive {
            shape.fill(Color.wegaSelectionLedge)
                .offset(y: WegaLayout.pillLedge)
                .overlay {
                    shape.fill(Color.wegaSelectionFill)
                        .overlay { shape.strokeBorder(Color.wegaSelectionOutline, lineWidth: WegaLayout.pillOutline) }
                }
        } else {
            shape.fill(Color.wegaCardSurface)
                .overlay { shape.strokeBorder(Color.wegaHairline, lineWidth: 1) }
        }
    }
}
