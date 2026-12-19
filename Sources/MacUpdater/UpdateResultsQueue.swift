import SwiftUI

struct UpdateResultsQueue: View {
    let presentation: UpdateBandPresentation
    let allowsRun: Bool
    let allowsPlan: Bool
    let help: String
    let onShowPlan: () -> Void
    let onRun: () -> Void
    var onShowQueue: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let onShowQueue {
                    Button(action: onShowQueue) {
                        Label(presentation.queueSummary, systemImage: "list.bullet.rectangle")
                            .font(.wega(.body, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .help(tr("Pokaż kolejkę w inspektorze"))
                    .accessibilityHint(tr("Pokaż kolejkę w inspektorze"))
                } else {
                    Text(presentation.queueSummary).font(.wega(.body, weight: .semibold))
                }
                if let protection = presentation.protectionText {
                    Label(protection, systemImage: "shield.lefthalf.filled")
                        .font(.wega(.caption))
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    planButton
                    updateButton
                }
                VStack(alignment: .trailing, spacing: 4) {
                    planButton
                    updateButton
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, WegaLayout.listGutter)
        .padding(.vertical, 10)
        .background(Color.wegaCardSurface)
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .contain)
    }

    private var planButton: some View {
        Button(tr("Pokaż, co dokładnie zrobię"), action: onShowPlan)
            .buttonStyle(.link)
            .font(.wega(.callout, weight: .semibold))
            .disabled(!allowsPlan || !presentation.showsPlanLink)
    }

    private var updateButton: some View {
        Button(presentation.buttonAccessibilityLabel, action: onRun)
            .buttonStyle(WegaPrimaryButtonStyle())
            .disabled(!allowsRun)
            .help(help)
    }
}
