import AppKit
import SwiftUI

/// Closes the menu-bar panel after an action that leads elsewhere („Otwórz Wegę”, a row, „Sprawdź
/// teraz”). A `.window` menu-bar extra does not close itself when one of its buttons is clicked,
/// and `@Environment(\.dismiss)` has not been verified to close it on a running macOS 26 build,
/// so the panel closes the window that hosts it, which `MenuBarPanelWindowReader` finds.
@MainActor
final class MenuBarPanelDismiss {
    weak var window: NSWindow?

    func callAsFunction() {
        window?.close()
    }
}

/// A zero-size view that hands its hosting window to a `MenuBarPanelDismiss` once it is in one.
struct MenuBarPanelWindowReader: View {
    let dismiss: MenuBarPanelDismiss

    var body: some View {
        HostingWindowReader { [dismiss] window in dismiss.window = window }
    }
}

struct HostingWindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow?) -> Void

    func makeNSView(context _: Context) -> WindowReportingView {
        let view = WindowReportingView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_: WindowReportingView, context _: Context) {}

    final class WindowReportingView: NSView {
        var onWindow: (@MainActor (NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindow?(window)
        }
    }
}
