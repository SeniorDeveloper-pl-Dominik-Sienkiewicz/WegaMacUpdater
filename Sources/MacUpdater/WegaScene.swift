import SwiftUI

enum WegaPortraitLocation: Int, Sendable {
    case none, band, body
}

/// A large empty-state portrait takes priority over a tool header, then the sidebar.
struct WegaDetailPortraitKey: PreferenceKey {
    static let defaultValue = WegaPortraitLocation.none
    static func reduce(value: inout WegaPortraitLocation, nextValue: () -> WegaPortraitLocation) {
        let next = nextValue()
        if next.rawValue > value.rawValue { value = next }
    }
}

extension EnvironmentValues {
    @Entry var wegaPortraitLocation = WegaPortraitLocation.none
    @Entry var wegaUndoActive = false
    @Entry var wegaPortraitSuppressed = false
}

enum WegaScene {
    static func scanResult(count: Int, complete: Bool) -> WegaPose {
        guard complete else { return .sad }
        return count == 0 ? .sleep : .alert
    }

    static func summary(updated: Int, planned: Int, complete: Bool) -> WegaPose {
        complete && planned > 0 && updated == planned ? .happy : .sad
    }

    static func canPlay(_ pose: WegaPose, portrait: WegaPortraitLocation, hidden: Bool) -> Bool {
        !hidden && portrait == .none && (pose == .idle || pose == .happy || pose == .sniff)
    }
}
