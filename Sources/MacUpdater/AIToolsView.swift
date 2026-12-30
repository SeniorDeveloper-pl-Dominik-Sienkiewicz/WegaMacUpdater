import MacUpdaterCore
import SwiftUI

/// „Narzędzia AI”: one screen for each state of the store. It only draws what
/// `AIToolsSectionText` decides; refreshing, stopping and Settings are the caller's.
struct AIToolsView: View {
    let store: AIToolsStore
    let updates: AIToolsUpdateAccess?
    @Binding var selection: AIToolsPluginID?
    let onRefresh: (String) -> Void
    let onStop: () -> Void
    let onOpenSettings: () -> Void

    @State private var isBandCollapsed = false
    @State private var awaitedEnd: AIToolsAwaitedEnd

    private let announcer: any AccessibilityAnnouncing = LiveAccessibilityAnnouncer()

    init(store: AIToolsStore, updates: AIToolsUpdateAccess? = nil, selection: Binding<AIToolsPluginID?>,
         onRefresh: @escaping (String) -> Void, onStop: @escaping () -> Void, onOpenSettings: @escaping () -> Void) {
        self.store = store
        self.updates = updates
        _selection = selection
        self.onRefresh = onRefresh
        self.onStop = onStop
        self.onOpenSettings = onOpenSettings
        _awaitedEnd = State(initialValue: AIToolsAwaitedEnd(opensEmpty: store.section == .firstRead))
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            content(now: context.date)
        }
        .onGeometryChange(for: Bool.self) {
            ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height)
        } action: {
            isBandCollapsed = $0
        }
        .onAppear { store.sectionOpened() }
        .onChange(of: store.result, initial: true) { dropGoneSelection() }
        .onChange(of: store.section) { dropGoneSelection() }
        .onChange(of: Progress(isChecking: store.isChecking, refreshes: store.refreshes)) { before, _ in
            announceEnd(after: before)
        }
        .onChange(of: store.setting) { _, setting in
            if setting == false { updates?.store.sectionSwitchedOff() }
        }
        .modifier(UpdateSheet(store: updates?.store))
    }

    /// Watched as one value: a refresh ends together with its check and only one of them is spoken.
    private struct Progress: Equatable {
        let isChecking: Bool
        let refreshes: [String: AIToolsRefreshState]
    }

    private struct UpdateSheet: ViewModifier {
        let store: AIToolsUpdateStore?

        func body(content: Content) -> some View {
            if let store { content.aiToolsUpdateSheet(store) } else { content }
        }
    }

    private func content(now: Date) -> some View {
        let section = store.section
        return VStack(spacing: 0) {
            if let band = AIToolsSectionText.band(section, result: store.result, age: store.age,
                                                  isChecking: store.isChecking, now: now,
                                                  rules: updates?.rules ?? [:]) {
                toolBand(band, section: section)
            }
            switch section {
            case .list:
                if let result = store.result { list(result, now: now) }
            case .firstRead:
                Spacer(minLength: 0)
            case .off, .zeroPlugins, .notFound, .noPermission, .damaged:
                if let state = AIToolsSectionText.emptyState(section, result: store.result) { hero(state) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .wegaCompanionHidden(AIToolsSectionText.hidesCompanion(section, isChecking: store.isChecking))
    }

    private func toolBand(_ band: AIToolsBand, section: AIToolsStore.Section) -> some View {
        let state: ToolMiniBandState = band.isScanning ? .scanning(progress: nil)
            : section == .zeroPlugins ? .empty : .calm
        return AIToolsBandView(
            title: AIToolsSectionText.title, summary: band.summary,
            action: band.hasButton
                ? ToolMiniBandAction(title: AIToolsSectionText.checkAgain) { checkAgain() }
                : nil,
            state: state, isCollapsed: isBandCollapsed
        )
        .padding([.top, .horizontal], WegaLayout.listGutter)
        .padding(.bottom, 12)
    }

    /// The band stays; the warning, the list and the catalogs scroll under it.
    private func list(_ result: AIToolsCheckResult, now: Date) -> some View {
        let warning = AIToolsSectionText.warning(age: store.age, result: result, now: now)
        return ScrollViewReader { rows in
            ScrollView {
                VStack(spacing: 0) {
                    if let warning {
                        WegaCallout(.warning, title: warning.title, message: warning.message)
                            .padding(.horizontal, WegaLayout.listGutter)
                            .padding(.bottom, 10)
                    }
                    AIToolsPluginListView(result: result, isCurrent: store.age == .current, isDimmed: warning != nil,
                                          now: now, updates: updates, selection: $selection,
                                          onFocus: { rows.scrollTo($0) })
                    AIToolsCatalogCard(result: result, context: store.refreshContext, now: now,
                                       onRefresh: onRefresh, onStop: onStop)
                        .padding(.horizontal, WegaLayout.listGutter)
                        .padding(.top, 12)
                }
                .padding(.bottom, WegaLayout.listGutter)
            }
        }
    }

    private func hero(_ state: AIToolsEmptyState) -> some View {
        EmptyHero(title: state.title, message: state.message, action: AnyView(button(state.action)))
    }

    @ViewBuilder private func button(_ action: AIToolsEmptyState.Action) -> some View {
        switch action {
        case .checkAgain:
            Button(AIToolsSectionText.checkAgain) { checkAgain() }
                .buttonStyle(WegaPrimaryButtonStyle())
                .disabled(store.isChecking)
        case .openSettings:
            Button(AIToolsSectionText.openSettings, action: onOpenSettings)
                .buttonStyle(WegaSecondaryButtonStyle())
        }
    }

    /// What VoiceOver hears when a check ends.
    static func announcement(
        _ section: AIToolsStore.Section, result: AIToolsCheckResult?, age: AIToolsStore.Age, now: Date,
        rules: [String: UpdatePolicyEntry] = [:]
    ) -> String? {
        let text: String? = switch section {
        case .list:
            AIToolsSectionText.warning(age: age, result: result, now: now).map { "\($0.title). \($0.message)" }
                ?? AIToolsSectionText.band(section, result: result, age: age, isChecking: false,
                                           now: now, rules: rules)?.summary
        case .zeroPlugins, .notFound, .noPermission, .damaged:
            AIToolsSectionText.emptyState(section, result: result)?.title
        case .off, .firstRead:
            nil
        }
        return text.map { "\(AIToolsSectionText.title): \($0)" }
    }

    private func checkAgain() {
        store.checkAgain()
        if store.isChecking { awaitedEnd.asked() }
    }

    private func dropGoneSelection() {
        let kept = AIToolsSectionText.keptSelection(selection, section: store.section, result: store.result)
        if kept != selection { selection = kept }
    }

    private func announceEnd(after before: Progress) {
        let refreshed = AIToolsSectionText.announcement(
            from: before.refreshes, in: store.refreshContext, catalogs: store.result?.catalogs ?? [], now: Date())
        let isSheetOpen = updates?.store.isOpen == true
        let isAwaited = before.isChecking && !store.isChecking && awaitedEnd.isSpoken(underSheet: isSheetOpen)
        let checked = isAwaited
            ? Self.announcement(store.section, result: store.result, age: store.age, now: Date(),
                                rules: updates?.rules ?? [:])
            : nil
        if !isSheetOpen, let text = refreshed ?? checked { announcer.announce(text) }
    }
}
