import SwiftUI

/// The page of one source: the band, its notes and the rows in their groups. It draws the page it
/// is given and reads nothing.
struct AIToolsSourceView: View {
    let source: AIToolsSource
    /// `nil` until the first read has ended.
    let page: AIToolsSourcePage?
    let isReading: Bool
    @Binding var selection: String?
    let onCheckAgain: () -> Void

    /// The groups the user opened or closed, against how they start.
    @State private var toggledGroups: Set<String> = []
    @State private var isNarrow = false
    /// The Tab stop of each group, by the group.
    @State private var tabStops: [String: String] = [:]
    /// The rows the lazy lists hold now. Only these can take focus.
    @State private var drawnEntries: Set<String> = []
    /// The row an arrow asked for before it was drawn; it takes focus once scrolling has drawn it.
    @State private var awaitedEntry: String?
    @FocusState private var focusedEntry: String?
    @State private var isBandCollapsed = false
    @State private var awaitedEnd: AIToolsAwaitedEnd
    @Environment(AIToolsChangeStore.self) private var changes: AIToolsChangeStore?

    /// The columns of the plugin list, so that the pages look alike.
    private nonisolated static let narrowWidth: CGFloat = 520
    private static let badgeWidth: CGFloat = 172
    private static let versionWidth: CGFloat = 128
    private static let rowInset: CGFloat = 12

    init(source: AIToolsSource, page: AIToolsSourcePage?, isReading: Bool, selection: Binding<String?>,
         onCheckAgain: @escaping () -> Void) {
        self.source = source
        self.page = page
        self.isReading = isReading
        _selection = selection
        self.onCheckAgain = onCheckAgain
        _awaitedEnd = State(initialValue: AIToolsAwaitedEnd(opensEmpty: page == nil))
    }

    private var isScanning: Bool { isReading || page == nil }

    /// What VoiceOver hears when a read ends.
    static func announcement(_ source: AIToolsSource, page: AIToolsSourcePage) -> String {
        "\(AIToolsSourceText.title(source)): \(page.summary)"
    }

    private let announcer: any AccessibilityAnnouncing = LiveAccessibilityAnnouncer()

    var body: some View {
        VStack(spacing: 0) {
            AIToolsBandView(
                title: AIToolsSourceText.title(source), summary: page?.summary ?? AIToolsSourceText.reading,
                action: ToolMiniBandAction(title: AIToolsSectionText.checkAgain) {
                    awaitedEnd.asked()
                    onCheckAgain()
                },
                state: isScanning ? .scanning(progress: nil) : .calm, isCollapsed: isBandCollapsed
            )
            .padding([.top, .horizontal], WegaLayout.listGutter)
            .padding(.bottom, 12)
            if let page {
                ScrollViewReader { rows in
                    ScrollView { content(page) }
                        .onChange(of: focusedEntry) { _, id in if let id { rows.scrollTo(id) } }
                        .onChange(of: awaitedEntry) { _, id in if let id { rows.scrollTo(id) } }
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: Bool.self) {
            ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height)
        } action: {
            isBandCollapsed = $0
        }
        .wegaCompanionHidden(isScanning)
        .onChange(of: isScanning) { _, scans in
            guard !scans else { return }
            let isSpoken = awaitedEnd.isSpoken(underSheet: changes?.isOpen == true)
            if isSpoken, let page { announcer.announce(Self.announcement(source, page: page)) }
        }
    }

    private func content(_ page: AIToolsSourcePage) -> some View {
        let groups = page.groups.filter { !$0.entries.isEmpty }
        let entries = groups.flatMap(\.entries)
        let columns = Columns(hasBadge: entries.contains { $0.badge != nil },
                              hasVersion: entries.contains { $0.version != nil })
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(page.notes.enumerated()), id: \.offset) { _, note in
                Text(note)
                    .font(.wega(.subheadline))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }
            if !groups.isEmpty {
                if !isNarrow { headers(columns) }
            } else if page.notes.isEmpty {
                WegaCard(padded: false) { nothing }
            }
            ForEach(groups) { group in
                if let title = group.title {
                    WegaDisclosure(isExpanded: isExpanded(group), leadingInset: 6) {
                        card(group, columns: columns).padding(.top, 8)
                    } label: {
                        groupTitle(title, count: group.entries.count)
                    }
                    .padding(.top, group.id == groups.first?.id ? 0 : 8)
                } else {
                    card(group, columns: columns)
                }
            }
        }
        .padding(.horizontal, WegaLayout.listGutter)
        .padding(.bottom, WegaLayout.listGutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self) { $0.size.width < Self.narrowWidth } action: { isNarrow = $0 }
    }

    private struct Columns {
        let hasBadge, hasVersion: Bool
    }

    private var nothing: some View {
        Text(AIToolsSourceText.nothingToShow)
            .font(.wega(.callout))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }

    private func headers(_ columns: Columns) -> some View {
        HStack(spacing: 8) {
            header(tr("Nazwa")).frame(maxWidth: .infinity, alignment: .leading)
            if columns.hasBadge { header(tr("Stan")).frame(width: Self.badgeWidth, alignment: .leading) }
            if columns.hasVersion { header(tr("Wersja")).frame(width: Self.versionWidth, alignment: .leading) }
        }
        .padding(.horizontal, Self.rowInset)
        .padding(.bottom, -4)
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.wega(.footnote, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .tracking(0.6)
    }

    private func isExpanded(_ group: AIToolsSourceGroup) -> Binding<Bool> {
        Binding {
            group.startsCollapsed == toggledGroups.contains(group.id)
        } set: { isExpanded in
            if isExpanded == group.startsCollapsed {
                toggledGroups.insert(group.id)
            } else {
                toggledGroups.remove(group.id)
            }
        }
    }

    private func groupTitle(_ title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.wega(.headline))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(count)").font(.wega(.callout, monospaced: true)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Lazy, because a group can hold a whole catalog.
    private func card(_ group: AIToolsSourceGroup, columns: Columns) -> some View {
        WegaCard(padded: false) {
            let ids = group.entries.map(\.id)
            let stop = AIToolsRowKeys.stop(in: ids, last: tabStops[group.id], drawn: drawnEntries)
            LazyVStack(spacing: 0) {
                ForEach(group.entries) { entry in
                    VStack(spacing: 0) {
                        row(entry, columns: columns, in: group.id, among: ids, isTabStop: entry.id == stop)
                        if entry.id != group.entries.last?.id { Divider().opacity(0.3).padding(.leading, 50) }
                    }
                    .onAppear {
                        drawnEntries.insert(entry.id)
                        if awaitedEntry == entry.id { focus(entry.id, in: group.id) }
                    }
                    .onDisappear { drawnEntries.remove(entry.id) }
                }
            }
        }
        .focusSection()
        .onChange(of: focusedEntry) { _, id in
            if let id, group.entries.contains(where: { $0.id == id }) { tabStops[group.id] = id }
        }
    }

    private func focus(_ id: String, in group: String) {
        awaitedEntry = nil
        tabStops[group] = id
        focusedEntry = id
    }

    private func move(from id: String, by offset: Int, in group: String, among ids: [String]) -> KeyPress.Result {
        guard let next = AIToolsRowKeys.neighbour(of: id, in: ids, offset: offset) else { return .ignored }
        if drawnEntries.contains(next) { focus(next, in: group) } else { awaitedEntry = next }
        return .handled
    }

    /// One accessible element; a click, Space and Return all select it, also when it already is,
    /// so the binding's owner can open the details again.
    private func row(_ entry: AIToolsSourceEntry, columns: Columns, in group: String, among ids: [String],
                     isTabStop: Bool) -> some View {
        let isSelected = selection == entry.id
        return HStack(spacing: 8) {
            identity(entry).frame(maxWidth: .infinity, alignment: .leading)
            if isNarrow {
                badge(entry)
            } else {
                if columns.hasBadge { badge(entry).frame(width: Self.badgeWidth, alignment: .leading) }
                if columns.hasVersion { version(entry).frame(width: Self.versionWidth, alignment: .leading) }
            }
        }
        .padding(.horizontal, Self.rowInset)
        .padding(.vertical, 9)
        .frame(minHeight: 48)
        .queueRowSelection(isSelected)
        .contentShape(Rectangle())
        .onTapGesture {
            focus(entry.id, in: group)
            selection = entry.id
        }
        .focusable(isTabStop)
        .focused($focusedEntry, equals: entry.id)
        .onKeyPress(keys: [.space, .return]) { _ in
            selection = entry.id
            return .handled
        }
        .onKeyPress(.upArrow) { move(from: entry.id, by: -1, in: group, among: ids) }
        .onKeyPress(.downArrow) { move(from: entry.id, by: 1, in: group, among: ids) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AIToolsSourceText.spoken(entry))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { selection = entry.id }
    }

    private func identity(_ entry: AIToolsSourceEntry) -> some View {
        HStack(spacing: 10) {
            PackageLetterIcon(name: entry.name)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name)
                    .font(.wega(.body, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(entry.name)
                if let detail = entry.detail {
                    Text(detail).font(.wega(.footnote)).foregroundStyle(.secondary).lineLimit(1).help(detail)
                }
                if isNarrow { version(entry) }
            }
        }
    }

    @ViewBuilder private func badge(_ entry: AIToolsSourceEntry) -> some View {
        if let badge = entry.badge {
            WegaBadge(label: badge.text, variant: badge.variant)
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
    }

    @ViewBuilder private func version(_ entry: AIToolsSourceEntry) -> some View {
        if let version = entry.version {
            Text(version)
                .font(.wega(.footnote, monospaced: true))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(version)
        } else if !isNarrow {
            Color.clear.frame(width: 0, height: 0)
        }
    }
}
