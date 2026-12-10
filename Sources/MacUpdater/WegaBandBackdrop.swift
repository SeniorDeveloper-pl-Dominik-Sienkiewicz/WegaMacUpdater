import AppKit
import SwiftUI

/// The band's gradient with its two glows and the code Wega sniffs, clipped to the band's
/// corners. The update band and the tool mini-band both draw it, so the two read as one family.
struct WegaBandBackdrop: View {
    let isScanning: Bool
    let cornerRadius: CGFloat

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.wegaBandStart, .wegaBandMid, .wegaBandEnd],
                startPoint: UnitPoint(x: 0.1, y: 0), endPoint: UnitPoint(x: 0.9, y: 1)
            )
            if contrast != .increased {
                glow(Color(nsColor: WegaPalette.lavender.dark.nsColor), center: UnitPoint(x: 0.1, y: 0.9))
                glow(Color(nsColor: WegaPalette.honey.dark.nsColor), center: UnitPoint(x: 0.96, y: 1.1))
            }
            ScanCodeBackdrop(isScanning: isScanning, color: .wegaBandAccentText)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, center: UnitPoint) -> some View {
        RadialGradient(
            colors: [color.opacity(0.45), color.opacity(0)],
            center: center, startRadius: 0, endRadius: 130
        )
    }
}
