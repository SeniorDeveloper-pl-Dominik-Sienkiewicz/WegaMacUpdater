import SwiftUI
import MacUpdaterCore

/// Every header and record receives the same column boundaries from its own available width.
/// Intrinsic text widths never influence the boundaries, even if a single version is very long.
struct UpdateTableGeometry: Layout {
    var spansVersions = false
    static let spacing: CGFloat = 6

    static let compactThreshold: CGFloat = 460

    var columns = UpdateColumnLayout()

    static func widths(for width: CGFloat) -> [CGFloat] {
        UpdateColumnLayout().widths(for: width)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        let widths = columns.widths(for: width)
        let heights = measuredHeights(subviews, widths: widths)
        let compact = columns.showSource && width < Self.compactThreshold
        let mainHeight = heights.enumerated().filter { !compact || $0.offset != 4 }.map(\.element).max() ?? 0
        return CGSize(width: width, height: mainHeight + (compact ? heights[4] + Self.spacing : 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = columns.widths(for: bounds.width)
        let compact = columns.showSource && bounds.width < Self.compactThreshold
        let sourceHeight = compact ? subviews[4].sizeThatFits(.init(width: widths[1], height: nil)).height : 0
        let mainHeight = bounds.height - (compact ? sourceHeight + Self.spacing : 0)
        var x = bounds.minX
        for index in subviews.indices {
            if index == 2 && !columns.showInstalled {
                if spansVersions {
                    subviews[index].place(at: CGPoint(x: x, y: bounds.minY + mainHeight / 2), anchor: .leading,
                                          proposal: .init(width: widths[3], height: nil))
                }
            } else if index == 4 && !columns.showSource {
                continue
            } else if compact, index == 4 {
                let nameX = bounds.minX + widths[0] + Self.spacing
                subviews[index].place(at: CGPoint(x: nameX, y: bounds.minY + mainHeight + Self.spacing),
                                      anchor: .topLeading, proposal: .init(width: widths[1], height: nil))
            } else {
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + mainHeight / 2), anchor: .leading,
                                      proposal: .init(width: spansVersions && index == 2 ? widths[2] + widths[3] + Self.spacing : widths[index], height: nil))
                x += widths[index] + Self.spacing
            }
        }
    }

    private func measuredHeights(_ subviews: Subviews, widths: [CGFloat]) -> [CGFloat] {
        subviews.indices.map { index in
            if index == 4 && !columns.showSource { return 0 }
            if index == 2 && !columns.showInstalled && !spansVersions { return 0 }
            if index == 2 && spansVersions {
                let width = widths[3] + (columns.showInstalled ? widths[2] + Self.spacing : 0)
                return subviews[index].sizeThatFits(.init(width: width, height: nil)).height
            }
            let width = index == 4 && widths[4] == 0 ? widths[1] : widths[index]
            return subviews[index].sizeThatFits(.init(width: width, height: nil)).height
        }
    }

}

struct UpdateTableColumns<Queue: View, Identity: View, Installed: View, Available: View,
                          Source: View, Rollback: View, Menu: View>: View {
    var spansVersions = false
    @Environment(\.updateColumns) private var columns
    @ViewBuilder let queue: () -> Queue
    @ViewBuilder let identity: () -> Identity
    @ViewBuilder let installed: () -> Installed
    @ViewBuilder let available: () -> Available
    @ViewBuilder let source: () -> Source
    @ViewBuilder let rollback: () -> Rollback
    @ViewBuilder let menu: () -> Menu

    var body: some View {
        UpdateTableGeometry(spansVersions: spansVersions, columns: columns) {
            VStack { queue() }
            VStack(alignment: .leading) { identity() }
            VStack(alignment: .leading) { if columns.showInstalled || spansVersions { installed() } }
            VStack(alignment: .leading) { available() }
            VStack(alignment: .leading) { if columns.showSource { source() } }
            VStack { rollback() }.frame(maxWidth: .infinity)
            VStack { menu() }.frame(maxWidth: .infinity)
        }
    }
}

struct UpdateTableVersion: View {
    let version: String?
    var previous: String? = nil
    var emphasis: VersionEmphasisKind = .normal

    var body: some View {
        let raw = version ?? "—"
        let prefix = Self.unchangedPrefix(from: previous, to: raw)
        versionText(raw, prefix: prefix)
            .font(.wega(.caption, monospaced: true))
            .lineLimit(1)
            .truncationMode(.middle)
            .help(raw)
            .accessibilityLabel(raw)
    }

    private func versionText(_ raw: String, prefix: String) -> Text {
        let color = previous == nil ? Color.secondary : emphasis.versionColor
        guard !prefix.isEmpty else { return Text(raw).foregroundStyle(color).fontWeight(.regular) }
        let unchanged = Text(prefix).foregroundStyle(.secondary)
        let changed = Text(String(raw.dropFirst(prefix.count))).foregroundStyle(color).fontWeight(.semibold)
        return Text("\(unchanged)\(changed)")
    }

    static func unchangedPrefix(from: String?, to: String) -> String {
        guard let from, from != to, from.first == to.first,
              from.wholeMatch(of: /[0-9]+(\.[0-9]+)+/) != nil,
              to.wholeMatch(of: /[0-9]+(\.[0-9]+)+/) != nil else { return "" }
        let left = from.split(separator: ".")
        let right = to.split(separator: ".")
        guard left.count == right.count else { return "" }
        let shared = zip(left, right).prefix { $0.0 == $0.1 }.map { String($0.0) }
        return shared.isEmpty ? "" : shared.joined(separator: ".") + "."
    }
}
