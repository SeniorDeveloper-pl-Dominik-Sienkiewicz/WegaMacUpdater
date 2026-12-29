import MacUpdaterCore
import SwiftUI

/// „Katalogi”: where Claude Code gets plugins from, how old each saved copy is, and the button
/// that refreshes it.
struct AIToolsCatalogCard: View {
    let result: AIToolsCheckResult
    let context: AIToolsRefreshContext
    let now: Date
    let onRefresh: (String) -> Void
    let onStop: () -> Void

    var body: some View {
        switch AIToolsCatalogText.content(of: result) {
        case .hidden:
            EmptyView()
        case .unreadableList:
            WegaCard {
                WegaCardHeader(icon: "shippingbox", title: AIToolsCatalogText.title)
                Text(AIToolsCatalogText.unreadableList)
                    .font(.wega(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(WegaLayout.cardPadding)
            }
        case .catalogs(let catalogs):
            WegaCard {
                WegaCardHeader(icon: "shippingbox", title: AIToolsCatalogText.title, count: catalogs.count,
                               caption: AIToolsCatalogText.caption)
                ForEach(catalogs) { catalog in
                    row(catalog)
                    if catalog.id != catalogs.last?.id {
                        Divider().opacity(0.3)
                    }
                }
            }
        }
    }

    private func row(_ catalog: AIToolsCatalog) -> some View {
        let control = AIToolsCatalogText.control(for: catalog, in: context, now: now)
        return HStack(spacing: 10) {
            Image(systemName: "shippingbox")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(catalog.name)
                    .font(.wega(.body, weight: .semibold))
                    .lineLimit(1)
                    .help(catalog.name)
                if let source = AIToolsCatalogText.source(of: catalog) {
                    Text(source)
                        .font(.wega(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(source)
                }
                HStack(spacing: 6) {
                    if control.action == .stop {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityHidden(true)
                    }
                    Text(control.text)
                        .font(.wega(.caption))
                        .foregroundStyle(control.isProblem ? AnyShapeStyle(Color.wegaDanger) : AnyShapeStyle(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            AIToolsRefreshButton(catalog: catalog, context: context, now: now, onRefresh: onRefresh, onStop: onStop,
                                 previousResultDate: result.checkedAt)
        }
        .padding(.horizontal, WegaLayout.cardPadding)
        .padding(.vertical, 9)
        .accessibilityElement(children: .contain)
    }
}
