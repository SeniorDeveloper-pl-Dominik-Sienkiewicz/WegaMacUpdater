import MacUpdaterCore
import SwiftUI

/// The plugin list of „Narzędzia AI”: the filters, the line with the date of the check, the rows
/// and the sentence about scopes. It only draws what `AIToolsPluginListText` decides; the screen
/// around it scrolls.
struct AIToolsPluginListView: View {
    let result: AIToolsCheckResult
    /// `false` for a previous result, which draws neither the date of the check nor the scopes.
    let isCurrent: Bool
    /// After a failed read the chips and versions dim; the rows stay readable and selectable.
    let isDimmed: Bool
    let now: Date
    let updates: AIToolsUpdateAccess?
    @Binding var selection: AIToolsPluginID?

    /// The screen's own, so each opening of the section starts at „Wszystkie”.
    @State private var filter = AIToolsFilter.all
    @State private var isNarrow = false

    /// Under this width the three columns do not fit and the version moves under the name.
    private nonisolated static let narrowWidth: CGFloat = 520
    private static let chipWidth: CGFloat = 172
    private static let versionWidth: CGFloat = 128
    private static let rowInset: CGFloat = 12
    private static let dimmedOpacity = 0.55

    init(result: AIToolsCheckResult, isCurrent: Bool, isDimmed: Bool, now: Date,
         updates: AIToolsUpdateAccess? = nil, selection: Binding<AIToolsPluginID?>) {
        self.result = result
        self.isCurrent = isCurrent
        self.isDimmed = isDimmed
        self.now = now
        self.updates = updates
        _selection = selection
    }

    var body: some View {
        let rows = AIToolsPluginListText.plugins(result.plugins, in: filter, rules: rules)
        VStack(alignment: .leading, spacing: 0) {
            pills
            if isCurrent {
                note(AIToolsPluginListText.checkedLine(result.checkedAt, now: now))
                    .padding(.bottom, 10)
            }
            if !isNarrow && !rows.isEmpty { headers }
            WegaCard(padded: false) { list(rows) }
            if let updates {
                AIToolsUpdateSelectionBar(plugins: result.plugins, updates: updates)
                    .padding(.horizontal, 6)
                    .padding(.top, 10)
            }
            if isCurrent {
                note(AIToolsPluginListText.scopeSentence(result))
                    .padding(.top, 10)
            }
        }
        .padding(.horizontal, WegaLayout.listGutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self) { $0.size.width < Self.narrowWidth } action: { isNarrow = $0 }
    }

    private var rules: [String: UpdatePolicyEntry] { updates?.rules ?? [:] }

    /// The checkboxes take a column only when some plugin can be ticked.
    private var hasCheckboxes: Bool {
        updates != nil && result.plugins.contains { $0.updateOffer(rules: rules) != nil }
    }

    private var pills: some View {
        HStack(spacing: 6) {
            ForEach(AIToolsFilter.allCases, id: \.self) { option in
                WegaPill(label: AIToolsPluginListText.label(option),
                         count: AIToolsPluginListText.plugins(result.plugins, in: option, rules: rules).count,
                         value: option, selection: $filter)
            }
        }
        .padding(.bottom, 10)
    }

    private var headers: some View {
        HStack(spacing: 8) {
            header(tr("Nazwa")).frame(maxWidth: .infinity, alignment: .leading)
            header(tr("Stan")).frame(width: Self.chipWidth, alignment: .leading)
            header(tr("Wersja")).frame(width: Self.versionWidth, alignment: .leading)
        }
        .padding(.leading, hasCheckboxes ? AIToolsUpdateCheckbox.width + Self.rowInset : 0)
        .padding(.horizontal, Self.rowInset)
        .padding(.bottom, 6)
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.wega(.footnote, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .tracking(0.6)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.wega(.subheadline))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6)
    }

    @ViewBuilder private func list(_ rows: [AIToolsPlugin]) -> some View {
        if rows.isEmpty, let text = AIToolsPluginListText.emptyText(filter) {
            Text(text)
                .font(.wega(.callout))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else {
            VStack(spacing: 0) {
                ForEach(rows) { plugin in
                    HStack(spacing: 0) {
                        if hasCheckboxes, let updates {
                            AIToolsUpdateCheckbox(plugin: plugin, updates: updates)
                                .padding(.leading, Self.rowInset)
                        }
                        row(plugin)
                    }
                    if plugin.id != rows.last?.id { Divider().opacity(0.3).padding(.leading, 50) }
                }
            }
        }
    }

    /// One accessible element; a click, Space and Return all select it, also when it already is,
    /// so the binding's owner can open the details again.
    private func row(_ plugin: AIToolsPlugin) -> some View {
        let isSelected = selection == plugin.id
        return HStack(spacing: 8) {
            identity(plugin).frame(maxWidth: .infinity, alignment: .leading)
            if isNarrow {
                chip(plugin)
            } else {
                chip(plugin).frame(width: Self.chipWidth, alignment: .leading)
                version(plugin).frame(width: Self.versionWidth, alignment: .leading)
            }
        }
        .padding(.horizontal, Self.rowInset)
        .padding(.vertical, 9)
        .frame(minHeight: 48)
        .queueRowSelection(isSelected)
        .contentShape(Rectangle())
        .onTapGesture { selection = plugin.id }
        .focusable()
        .onKeyPress(keys: [.space, .return]) { _ in
            selection = plugin.id
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AIToolsPluginListText.spoken(plugin, rules: rules))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { selection = plugin.id }
    }

    private func identity(_ plugin: AIToolsPlugin) -> some View {
        let detail = AIToolsPluginListText.detail(of: plugin, rules: rules)
        return HStack(spacing: 10) {
            PackageLetterIcon(name: plugin.displayName)
            VStack(alignment: .leading, spacing: 1) {
                Text(plugin.displayName)
                    .font(.wega(.body, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(plugin.displayName)
                if !detail.isEmpty {
                    Text(detail).font(.wega(.footnote)).foregroundStyle(.secondary).lineLimit(1)
                }
                if isNarrow { version(plugin) }
            }
        }
    }

    private func chip(_ plugin: AIToolsPlugin) -> some View {
        let chip = AIToolsChip(plugin.comparison)
        return WegaBadge(label: chip.text, variant: chip.variant)
            .opacity(isDimmed ? Self.dimmedOpacity : 1)
    }

    @ViewBuilder private func version(_ plugin: AIToolsPlugin) -> some View {
        if let version = AIToolsPluginListText.version(of: plugin) {
            Group {
                if let newer = version.newer {
                    Text("\(version.installed) → \(Text(newer).bold().foregroundStyle(Color.primary))")
                        .help("\(version.installed) → \(newer)")
                } else {
                    Text(version.installed).help(version.installed)
                }
            }
            .font(.wega(.footnote, monospaced: true))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .opacity(isDimmed ? Self.dimmedOpacity : 1)
        }
    }
}
