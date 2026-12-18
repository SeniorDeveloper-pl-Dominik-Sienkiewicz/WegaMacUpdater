import SwiftUI

private struct WegaControlFocus<Outline: Shape>: ViewModifier {
    let outline: Outline

    @Environment(\.isFocused) private var isFocused
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            if isFocused {
                outline.stroke(Color.wegaFocusRing, lineWidth: contrast == .increased ? 3 : 2)
                    .padding(-3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func wegaControlFocus<Outline: Shape>(_ outline: Outline) -> some View {
        modifier(WegaControlFocus(outline: outline))
    }
}
