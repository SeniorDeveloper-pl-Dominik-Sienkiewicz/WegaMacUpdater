import SwiftUI

enum TableDensity: String, CaseIterable, Codable {
    case compact, comfortable

    var title: String {
        switch self {
        case .compact: tr("Kompaktowa")
        case .comfortable: tr("Komfortowa")
        }
    }
}

struct UpdateColumnLayout: Codable, Equatable {
    var density: TableDensity = .comfortable
    var showInstalled = true
    var showSource = true
    private var name: CGFloat?
    private var installed: CGFloat?
    private var available: CGFloat?

    var padding: CGFloat { density == .compact ? 6 : WegaLayout.updateRowPadding }

    var isValid: Bool {
        [name, installed, available].compactMap { $0 }.allSatisfy { $0.isFinite && $0 > 0 && $0 <= 16384 }
    }

    mutating func adjust(_ column: UpdateSortColumn, by delta: CGFloat, width: CGFloat) {
        guard width.isFinite, width > 0, delta.isFinite else { return }
        let current = widths(for: width)
        switch column {
        case .name: name = max(80, current[1] + delta)
        case .installed where showInstalled: installed = max(36, current[2] + delta)
        case .available where current[4] > 0: available = max(36, current[3] + delta)
        default: return
        }
        let clamped = widths(for: width)
        switch column {
        case .name: name = clamped[1]
        case .installed: installed = clamped[2]
        case .available: available = clamped[3]
        default: break
        }
    }

    func widths(for width: CGFloat) -> [CGFloat] {
        let source = showSource && width >= UpdateTableGeometry.compactThreshold
        let gaps: CGFloat = 4 + (source ? 1 : 0) + (showInstalled ? 1 : 0)
        let space = max(0, width - WegaLayout.queueCircleSize - 60 - gaps * UpdateTableGeometry.spacing)
        if name == nil && installed == nil && available == nil && showSource && showInstalled && width >= 300 {
            let version = space * (source ? 0.20 : 0.24)
            return [WegaLayout.queueCircleSize, space * (source ? 0.39 : 0.52), version, version, source ? space * 0.21 : 0, 32, 28]
        }
        let minimum: [CGFloat] = [80, showInstalled ? 36 : 0, 36, source ? 48 : 0]
        let scale = min(1, space / minimum.reduce(0, +))
        let limits = minimum.map { $0 * scale }
        let weights: [CGFloat] = [source ? 39 : 52, showInstalled ? 20 : 0, 20, source ? 21 : 0]
        let preferred = [name, installed, available, nil]
        var rest = space
        var result = [WegaLayout.queueCircleSize]
        for index in weights.indices {
            let weight = weights[index]
            let remaining = weights[(index + 1)...].reduce(0, +)
            let reserve = limits[(index + 1)...].reduce(0, +)
            let ideal = rest * weight / max(1, weight + remaining)
            let chosen = min(max(limits[index], preferred[index] ?? ideal), rest - reserve)
            let value = weight == 0 ? 0 : remaining == 0 ? rest : max(0, chosen)
            result.append(value)
            rest -= value
        }
        return result + [32, 28]
    }
}

extension EnvironmentValues {
    @Entry var updateColumns = UpdateColumnLayout()
}

struct ColumnGrip: View {
    let title: String
    let onDrag: (CGFloat) -> Void
    @State private var previous: CGFloat = 0
    @State private var hovering = false

    var body: some View {
        Rectangle()
            .fill(hovering ? Color.wegaHoney : Color.secondary.opacity(0.45))
            .frame(width: hovering ? 2 : 1, height: 18)
            .frame(width: 10, height: 26)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    onDrag(value.translation.width - previous)
                    previous = value.translation.width
                }
                .onEnded { _ in previous = 0 })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(trf("Szerokość kolumny: %@", title))
            .accessibilityAdjustableAction { direction in onDrag(direction == .increment ? 12 : -12) }
            .help(trf("Szerokość kolumny: %@", title))
    }
}
