import SwiftUI

/// The split view can borrow the sidebar's space while the inspector is open.
/// Only restore a sidebar hidden by this policy. A manual toggle takes precedence.
struct WindowColumnLayout {
    static let sidebarWidth: CGFloat = 240
    static let inspectorMinWidth: CGFloat = 280
    static let inspectorIdealWidth: CGFloat = 340
    static let inspectorMaxWidth: CGFloat = 460
    static let threeColumnWidth = sidebarWidth + inspectorIdealWidth
        + WegaLayout.bandNarrowBreakpoint + 2 * WegaLayout.listGutter + 2

    private(set) var visibility: NavigationSplitViewVisibility = .all
    private var borrowedSidebar = false

    mutating func userSelected(_ newValue: NavigationSplitViewVisibility) {
        guard visibility != newValue else { return }
        visibility = newValue
        borrowedSidebar = false
    }

    mutating func adapt(compact: Bool, inspectorVisible: Bool) {
        if compact && inspectorVisible {
            if visibility != .detailOnly {
                visibility = .detailOnly
                borrowedSidebar = true
            }
        } else if borrowedSidebar {
            visibility = .all
            borrowedSidebar = false
        }
    }
}
