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

    private let announcer: any AccessibilityAnnouncing = LiveAccessibilityAnnouncer()

    init(store: AIToolsStore, updates: AIToolsUpdateAccess? = nil, selection: Binding<AIToolsPluginID?>,
         onRefresh: @escaping (String) -> Void, onStop: @escaping () -> Void, onOpenSettings: @escaping () -> Void) {
        self.store = store
        self.updates = updates
        _selection = selection
        self.onRefresh = onRefresh
        self.onStop = onStop
        self.onOpenSettings = onOpenSettings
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
        .onChange(of: store.refreshes) { before, _ in announceEnd(after: before) }
        .modifier(UpdateSheet(store: updates?.store))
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
        return ToolMiniBand(
            title: AIToolsSectionText.title, summary: band.summary,
            action: band.hasButton
                ? ToolMiniBandAction(title: AIToolsSectionText.checkAgain) { store.checkAgain() }
                : nil,
            state: state, isCollapsed: isBandCollapsed
        )
        .padding([.top, .horizontal], WegaLayout.listGutter)
        .padding(.bottom, 12)
    }

    /// The band stays; the warning, the list and the catalogs scroll under it.
    private func list(_ result: AIToolsCheckResult, now: Date) -> some View {
        let warning = AIToolsSectionText.warning(age: store.age, result: result, now: now)
        return ScrollView {
            VStack(spacing: 0) {
                if let warning {
                    WegaCallout(.warning, title: warning.title, message: warning.message)
                        .padding(.horizontal, WegaLayout.listGutter)
                        .padding(.bottom, 10)
                }
                AIToolsPluginListView(result: result, isCurrent: store.age == .current, isDimmed: warning != nil,
                                      now: now, updates: updates, selection: $selection)
                AIToolsCatalogCard(result: result, context: store.refreshContext, now: now,
                                   onRefresh: onRefresh, onStop: onStop)
                    .padding(.horizontal, WegaLayout.listGutter)
                    .padding(.top, 12)
            }
            .padding(.bottom, WegaLayout.listGutter)
        }
    }

    private func hero(_ state: AIToolsEmptyState) -> some View {
        EmptyHero(title: state.title, message: state.message, action: AnyView(button(state.action)))
    }

    @ViewBuilder private func button(_ action: AIToolsEmptyState.Action) -> some View {
        switch action {
        case .checkAgain:
            Button(AIToolsSectionText.checkAgain) { store.checkAgain() }
                .buttonStyle(WegaPrimaryButtonStyle())
                .disabled(store.isChecking)
        case .openSettings:
            Button(AIToolsSectionText.openSettings, action: onOpenSettings)
                .buttonStyle(WegaSecondaryButtonStyle())
        }
    }

    private func dropGoneSelection() {
        let kept = AIToolsSectionText.keptSelection(selection, section: store.section, result: store.result)
        if kept != selection { selection = kept }
    }

    private func announceEnd(after before: [String: AIToolsRefreshState]) {
        let text = AIToolsSectionText.announcement(
            from: before, in: store.refreshContext, catalogs: store.result?.catalogs ?? [], now: Date())
        if let text { announcer.announce(text) }
    }
}
