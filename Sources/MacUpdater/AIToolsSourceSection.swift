import MacUpdaterCore
import SwiftUI

/// „Narzędzia AI” as a whole: the source picker and the page it chose.
struct AIToolsSourceSection: View {
    let plugins: AIToolsStore
    let sources: AIToolsSourcesStore
    let updates: AIToolsUpdateAccess?
    let changes: AIToolsChangeStore?
    @Binding var pluginSelection: AIToolsPluginID?
    @Binding var entrySelection: String?
    let onRefresh: (String) -> Void
    let onStop: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        if let changes { section.aiToolsChangeSheet(changes) } else { section }
    }

    private var section: some View {
        VStack(spacing: 0) {
            if !sources.isSwitchedOff, !sources.sources.isEmpty {
                AIToolsSourcePicker(sources: sources.sources,
                                    selection: Binding { sources.page } set: { sources.open($0) })
                    .padding([.top, .horizontal], WegaLayout.listGutter)
            }
            content
        }
        .onAppear {
            sources.probeAgain()
            sources.open(sources.page)
        }
        .onChange(of: sources.isSwitchedOff) { _, isOff in
            if isOff { changes?.sectionSwitchedOff() } else { sources.open(sources.page) }
        }
    }

    @ViewBuilder private var content: some View {
        if sources.isSwitchedOff, !plugins.isClaudeCodeFound {
            switchedOff
        } else if !sources.isSwitchedOff, case .source(let source) = sources.page {
            AIToolsSourceView(
                source: source, page: sources.readings[source]?.page(),
                isReading: sources.runningReads[source] != nil,
                selection: $entrySelection, onCheckAgain: { sources.checkAgain(source) }
            )
            .id(source)
        } else {
            AIToolsView(store: plugins, updates: updates, selection: $pluginSelection, onRefresh: onRefresh, onStop: onStop,
                        onOpenSettings: onOpenSettings)
        }
    }

    /// `AIToolsView` draws this state only on a Mac with Claude Code.
    @ViewBuilder private var switchedOff: some View {
        if let state = AIToolsSectionText.emptyState(.off, result: nil) {
            EmptyHero(title: state.title, message: state.message, action: AnyView(
                Button(AIToolsSectionText.openSettings, action: onOpenSettings)
                    .buttonStyle(WegaSecondaryButtonStyle())
            ))
            .wegaCompanionHidden(true)
        }
    }
}

/// The pages as one row of pills. Too narrow for them, it becomes a pop-up menu with the same
/// pages, like the scope bar of „Aktualizacje”.
struct AIToolsSourcePicker: View {
    let sources: [AIToolsSource]
    @Binding var selection: AIToolsPage

    private var pages: [AIToolsPage] { [.plugins] + sources.map { .source($0) } }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                ForEach(pages, id: \.self) { page in
                    WegaPill(label: AIToolsSourceText.title(page), value: page, selection: $selection)
                }
            }
            .fixedSize()
            Picker(AIToolsSourceText.pickerLabel, selection: $selection) {
                ForEach(pages, id: \.self) { page in
                    Text(AIToolsSourceText.title(page)).tag(page)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AIToolsSourceText.pickerLabel)
    }
}
