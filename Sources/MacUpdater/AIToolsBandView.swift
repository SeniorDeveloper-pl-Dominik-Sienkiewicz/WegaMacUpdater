import SwiftUI

/// The tool band of „Narzędzia AI”. Where the column is too narrow for its one line, the summary and
/// the button move under the band, so no text is cut. With the same summary, a check that starts or
/// ends does not change which of the two it is; a summary of another length still can.
struct AIToolsBandView: View {
    let title: String
    let summary: String
    let action: ToolMiniBandAction?
    let state: ToolMiniBandState
    let isCollapsed: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ToolMiniBand(title: title, summary: summary, action: action, state: state, isCollapsed: isCollapsed,
                         reservesProgress: true)
            VStack(alignment: .leading, spacing: 8) {
                ToolMiniBand(title: title, summary: "", action: nil, state: state, isCollapsed: isCollapsed)
                HStack(spacing: 8) {
                    Text(summary)
                        .font(.wega(.callout))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let action {
                        Button(action.title) { action.perform() }
                            .buttonStyle(WegaPrimaryButtonStyle())
                            .disabled(!state.allowsAction)
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 6)
            }
        }
    }
}
