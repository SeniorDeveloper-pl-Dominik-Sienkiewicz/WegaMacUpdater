import AppKit
import SwiftUI

enum WegaAppearance: String, CaseIterable {
    case system, light, dark

    static let storageKey = "wega.appearance"

    static func stored(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: storageKey).flatMap(Self.init(rawValue:)) ?? .system
    }

    var title: String {
        switch self {
        case .system: tr("Systemowy")
        case .light: tr("Jasny")
        case .dark: tr("Ciemny")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    @MainActor var nativeAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

private struct WegaAppearanceModifier: ViewModifier {
    @AppStorage(WegaAppearance.storageKey) private var appearance = WegaAppearance.system

    func body(content: Content) -> some View {
        content.preferredColorScheme(appearance.colorScheme)
    }
}

extension View {
    func wegaAppearance() -> some View {
        modifier(WegaAppearanceModifier())
    }
}

struct AppearanceSettingsCard: View {
    @AppStorage(WegaAppearance.storageKey) private var appearance = WegaAppearance.system

    var body: some View {
        WegaCard {
            WegaCardHeader(icon: "circle.lefthalf.filled", title: tr("Wygląd"),
                           caption: tr("W trybie systemowym wygląd Wegi zmienia się razem z macOS."))
            Picker(tr("Wygląd"), selection: $appearance) {
                ForEach(WegaAppearance.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(WegaLayout.cardPadding)
        }
    }
}
