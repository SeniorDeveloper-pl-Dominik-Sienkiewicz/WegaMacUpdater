import SwiftUI

/// Whether a screen below `DetailColumn` already shows Wega — an empty or scanning tool — so the
/// sidebar's card steps aside. One screen asking is enough, so the values combine with "or".
struct WegaCompanionHiddenKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension View {
    /// Reports to `DetailColumn` that this screen draws Wega itself, so the sidebar's card is
    /// hidden. Attach it to the screen's drawn root, never to a view that may be empty.
    ///
    /// Added to what the content already reports rather than replacing it, as
    /// `preference(key:value:)` would.
    func wegaCompanionHidden(_ hidden: Bool) -> some View {
        transformPreference(WegaCompanionHiddenKey.self) { $0 = $0 || hidden }
    }
}
