import SwiftUI
import AppKit

/// The menu-bar item itself: Wega's head, badged with the update count when > 0.
///
/// It used to be `shippingbox` — a parcel standing in for an app whose whole face is a dog.
/// `WegaHeadGlyph` draws the same head as the app icon, as a template image, so the bar tints it
/// for light, dark and the inverted state it takes on while the menu is open.
struct MenuBarLabel: View {
    let status: MenuBarStatusPresentation
    @Environment(\.openWindow) private var openWindow

    private var count: Int { status.count }

    var body: some View {
        Group {
            if status.showsResults && count > 0 {
                Label { Text("\(count)") } icon: { Image(nsImage: WegaHeadGlyph.menuBarImage) }
            } else {
                Image(nsImage: WegaHeadGlyph.menuBarImage)
            }
        }
        .accessibilityLabel(status.accessibilityLabel)
        .onAppear {
            // The label is the one view that always exists, so a notification clicked while the
            // window is closed can still open it.
            NotificationRouter.shared.openMainWindow = { openWindow(id: "main") }
        }
    }
}
