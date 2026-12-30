import SwiftUI

/// The mini-band's one honey button: what it says and what it does. A band given no action
/// draws no button.
struct ToolMiniBandAction {
    let title: String
    let perform: @MainActor () -> Void
}

/// What the tool screen is doing, which decides Wega's head and whether the button can be
/// pressed.
enum ToolMiniBandState: Equatable {
    case calm
    /// `progress` is the fraction of the scan done, or `nil` while its size is not known yet.
    case scanning(progress: Double?)
    case empty
    /// The summary reads the failure; Wega is not drawn next to an error.
    case failed

    var headPose: WegaPose? {
        switch self {
        case .calm, .empty: .idle
        case .scanning:     .sniff
        case .failed:       nil
        }
    }

    var isScanning: Bool {
        if case .scanning = self { true } else { false }
    }

    var allowsAction: Bool { !isScanning }
}

enum ToolMiniBandLayout {
    /// Whether a detail column `availableHeight` tall shows the one-line band.
    static func isCollapsed(availableHeight: CGFloat) -> Bool {
        availableHeight < WegaLayout.miniBandCollapseThreshold
    }
}

/// The tool screens' band: the update band's backdrop and border at 112 pt, with Wega's head,
/// the tool's name, one summary line and at most one honey button. Collapsed, it is one 44 pt
/// line saying "name · summary" with the same button. Its height is fixed in every state, so
/// the list under it never moves.
struct ToolMiniBand: View {
    let title: String
    let summary: String
    let action: ToolMiniBandAction?
    let state: ToolMiniBandState
    var isCollapsed = false
    /// Keeps the place of the progress bar while nothing is scanned, so the band asks for the same
    /// width in every state.
    var reservesProgress = false
    @Environment(\.wegaUndoActive) private var undoActive

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let progressSize = CGSize(width: 90, height: 4)

    private var radius: CGFloat {
        isCollapsed ? WegaLayout.miniBandCollapsedRadius : WegaLayout.miniBandRadius
    }

    var body: some View {
        content
            .padding(.horizontal, isCollapsed ? 12 : 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: isCollapsed ? WegaLayout.miniBandCollapsedHeight : WegaLayout.miniBandHeight)
            .foregroundStyle(Color.wegaBandText)
            .background { WegaBandBackdrop(isScanning: state.isScanning, cornerRadius: radius) }
            .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var content: some View {
        if isCollapsed {
            HStack(spacing: 8) {
                head(size: WegaLayout.miniBandCollapsedHead)
                Text(title)
                    .font(.wega(.callout, weight: .semibold))
                    .lineLimit(1)
                    .layoutPriority(1)
                    .accessibilityAddTraits(.isHeader)
                summaryLine(prefix: "· ")
                    .frame(maxWidth: .infinity, alignment: .leading)
                button
            }
        } else {
            HStack(spacing: 14) {
                head(size: WegaLayout.miniBandHead)
                VStack(alignment: .leading, spacing: WegaLayout.compactSpacing) {
                    Text(title)
                        .font(.wega(.title2, weight: .bold))
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    summaryLine(prefix: "")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                button
            }
        }
    }

    @ViewBuilder
    private func head(size: CGFloat) -> some View {
        if let pose = state.headPose {
            WegaHead(pose: undoActive ? .returning : pose, size: size, location: .band)
                .sniffing(state.isScanning)
                .accessibilityHidden(true)
        }
    }

    private func summaryLine(prefix: String) -> some View {
        HStack(spacing: 8) {
            if !summary.isEmpty {
                Text(verbatim: prefix + summary)
                    .font(.wega(.callout))
                    .foregroundStyle(Color.wegaBandSecondaryText)
                    .lineLimit(1)
            }
            if case .scanning(let progress) = state {
                progressBar(progress)
            } else if reservesProgress {
                Color.clear.frame(width: Self.progressSize.width, height: Self.progressSize.height)
            }
        }
    }

    @ViewBuilder
    private func progressBar(_ progress: Double?) -> some View {
        Group {
            if let progress {
                Capsule()
                    .fill(Color.wegaBandText.opacity(0.25))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(Color.wegaHoneyFill)
                                .frame(width: proxy.size.width * min(max(progress, 0), 1))
                        }
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: progress)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(Color.wegaHoneyFill)
            }
        }
        .frame(width: Self.progressSize.width, height: Self.progressSize.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Postęp skanowania"))
    }

    @ViewBuilder
    private var button: some View {
        if let action {
            Button(action.title) { action.perform() }
                .buttonStyle(WegaPrimaryButtonStyle())
                .disabled(!state.allowsAction)
                .fixedSize()
        }
    }
}
