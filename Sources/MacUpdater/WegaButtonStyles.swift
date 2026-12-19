import SwiftUI

/// The primary action: a honey fill with an ink outline and a ledge under it, the same
/// offset-shadow language as the queue circle and the selected row. Disabled, it falls back to
/// a dashed outline with no fill, so a button that cannot be pressed never looks like one.
struct WegaPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: WegaLayout.rowRadius, style: .continuous)
        let pressed = configuration.isPressed && isEnabled
        configuration.label
            .font(.wega(.callout, weight: .semibold))
            .foregroundStyle(isEnabled ? Color.wegaInk : Color.secondary)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: WegaLayout.pillHeight)
            .background {
                if isEnabled {
                    shape.fill(Color.wegaActionLedge)
                        .offset(y: pressed ? 0 : WegaLayout.primaryButtonLedge)
                        .overlay {
                            shape.fill(Color.wegaHoneyFill)
                                .overlay { shape.strokeBorder(Color.wegaActionOutline, lineWidth: WegaLayout.primaryButtonOutline) }
                        }
                } else {
                    shape.strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
            .padding(.bottom, WegaLayout.primaryButtonLedge)
            .offset(y: pressed ? WegaLayout.primaryButtonLedge : 0)
            .contentShape(shape)
            .wegaControlFocus(shape)
    }
}

/// The quiet action: it sits on the card surface with a hairline edge and no ledge.
struct WegaSecondaryButtonStyle: ButtonStyle {
    var labelLineLimit: Int = 1
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: WegaLayout.rowRadius, style: .continuous)
        configuration.label
            .font(.wega(.callout, weight: .medium))
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
            .lineLimit(labelLineLimit)
            .padding(.horizontal, 14)
            .frame(minHeight: WegaLayout.pillHeight)
            .background(configuration.isPressed ? Color.primary.opacity(0.06) : Color.wegaCardSurface, in: shape)
            .overlay {
                shape.strokeBorder(
                    contrast == .increased ? Color.primary : Color.wegaHairline,
                    lineWidth: contrast == .increased ? 2 : 1
                )
            }
            .contentShape(shape)
            .wegaControlFocus(shape)
    }
}
