import SwiftUI

/// The chip a row state draws, as data so the state's look is checkable without rendering.
struct WegaFamilyRowChip: Equatable {
    let label: String
    let variant: WegaBadgeVariant
}

/// The states every list row shares. Only `dangerous` is red, and only in the icon.
enum WegaFamilyRowState: Equatable {
    case normal
    case selected
    case inProgress(chip: String, progress: Double)
    case failed(String)
    case current(String)
    case dangerous

    var chip: WegaFamilyRowChip? {
        switch self {
        case .normal, .selected, .dangerous: return nil
        case .inProgress(let chip, _):       return WegaFamilyRowChip(label: chip, variant: .inProgress)
        case .failed(let sentence):          return WegaFamilyRowChip(label: sentence, variant: .danger)
        case .current(let label):            return WegaFamilyRowChip(label: label, variant: .success)
        }
    }

    var progress: Double? {
        if case .inProgress(_, let fraction) = self { return min(max(fraction, 0), 1) }
        return nil
    }

    var iconTint: Color { self == .dangerous ? .wegaDanger : .secondary }
}

/// One list row: an optional queue circle, an icon, a title and detail line, a state chip and a
/// trailing monospaced value. The selected state is the shared lavender row surface.
struct WegaFamilyRow: View {
    let icon: String
    let title: String
    let detail: String
    let value: String?
    var state: WegaFamilyRowState = .normal
    var isChosen: Binding<Bool>?
    /// An app bundle whose own icon takes the symbol's place, as on the Updates rows.
    let appIcon: URL?

    private static let iconSize: CGFloat = 28

    init(icon: String, title: String, detail: String, value: String? = nil,
         state: WegaFamilyRowState = .normal, isChosen: Binding<Bool>? = nil, appIcon: URL? = nil) {
        self.icon = icon
        self.title = title
        self.detail = detail
        self.value = value
        self.state = state
        self.isChosen = isChosen
        self.appIcon = appIcon
    }

    var body: some View {
        HStack(spacing: 12) {
            if let isChosen {
                Toggle(isOn: isChosen) { EmptyView() }
                    .toggleStyle(WegaQueueToggleStyle())
                    .labelsHidden()
                    .accessibilityLabel(title)
            }
            Group {
                if let appIcon {
                    AppIcon(path: appIcon, size: Self.iconSize)
                } else {
                    Image(systemName: icon)
                        .font(.wega(.title3))
                        .foregroundStyle(state.iconTint)
                        .frame(width: Self.iconSize)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.wega(.body, weight: .semibold)).lineLimit(1)
                Text(detail).font(.wega(.footnote)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let chip = state.chip {
                HStack(spacing: 6) {
                    WegaBadge(label: chip.label, variant: chip.variant)
                    if let progress = state.progress { bar(progress) }
                }
            }
            if let value {
                Text(value).font(.wega(.subheadline, monospaced: true)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
        .queueRowSelection(state == .selected)
    }

    private func bar(_ fraction: Double) -> some View {
        Capsule()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 36, height: 4)
            .overlay(alignment: .leading) {
                Capsule().fill(Color.wegaHoneyFill).frame(width: 36 * fraction, height: 4)
            }
            .accessibilityHidden(true)
    }
}
