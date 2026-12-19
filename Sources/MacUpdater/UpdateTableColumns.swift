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

    struct Measurement {
        let width: CGFloat
        let columns: UpdateColumnLayout
        let spansVersions: Bool
        let widths: [CGFloat]
        let height: CGFloat
        let sourceInset: CGFloat
    }

    struct Cache {
        var last: Measurement?
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.last = nil
    }

    func measure(width: CGFloat, cache: inout Cache, cellHeight: (Int, CGFloat) -> CGFloat) -> Measurement {
        if let last = cache.last, last.width == width, last.columns == columns, last.spansVersions == spansVersions {
            return last
        }
        let widths = columns.widths(for: width)
        var mainHeight: CGFloat = 0
        var sourceInset: CGFloat = 0
        for index in widths.indices {
            if index == 4 {
                guard columns.showSource else { continue }
                if width < Self.compactThreshold {
                    sourceInset = cellHeight(index, widths[1]) + Self.spacing
                    continue
                }
            }
            if index == 2 && !columns.showInstalled && !spansVersions { continue }
            let cellWidth = index == 2 && spansVersions
                ? widths[3] + (columns.showInstalled ? widths[2] + Self.spacing : 0)
                : widths[index]
            mainHeight = max(mainHeight, cellHeight(index, cellWidth))
        }
        let result = Measurement(width: width, columns: columns, spansVersions: spansVersions, widths: widths,
                                 height: mainHeight + sourceInset, sourceInset: sourceInset)
        cache.last = result
        return result
    }

    private func measurement(_ width: CGFloat, _ subviews: Subviews, _ cache: inout Cache) -> Measurement {
        measure(width: width, cache: &cache) { index, proposed in
            subviews[index].sizeThatFits(.init(width: proposed, height: nil)).height
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let result = measurement(proposal.width ?? 600, subviews, &cache)
        return CGSize(width: result.width, height: result.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let result = measurement(bounds.width, subviews, &cache)
        let widths = result.widths
        let compact = result.sourceInset > 0
        let mainHeight = bounds.height - result.sourceInset
        var x = bounds.minX
        for index in subviews.indices {
            if index == 2 && !columns.showInstalled {
                if spansVersions {
                    subviews[index].place(at: CGPoint(x: x, y: bounds.minY + mainHeight / 2), anchor: .leading,
                                          proposal: .init(width: widths[3], height: nil))
                }
            } else if index == 4 && !columns.showSource {
                continue
            } else if index == 5 || index == 6 {
                subviews[index].place(at: CGPoint(x: x + widths[index] / 2, y: bounds.minY + mainHeight / 2),
                                      anchor: .center, proposal: .init(width: widths[index], height: nil))
                x += widths[index] + Self.spacing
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
            VStack { rollback() }
            VStack { menu() }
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
