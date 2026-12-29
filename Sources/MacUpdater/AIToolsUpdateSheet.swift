import MacUpdaterCore
import SwiftUI

extension View {
    /// The one sheet for the preview, the run and the result. Attach it once, to the root of the section.
    func aiToolsUpdateSheet(_ store: AIToolsUpdateStore) -> some View {
        let isOpen = store.isOpen
        return sheet(isPresented: Binding(get: { store.isOpen }, set: { if !$0 { store.close() } })) {
            AIToolsUpdateSheet(store: store)
        }
        .wegaAttention(isOpen)
    }
}

struct AIToolsUpdateSheet: View {
    let store: AIToolsUpdateStore

    private let announcer: any AccessibilityAnnouncing = LiveAccessibilityAnnouncer()

    init(store: AIToolsUpdateStore) {
        self.store = store
    }

    var body: some View {
        Group {
            switch store.phase {
            case .idle: EmptyView()
            case .preparing: preparing
            case .preview(let preview): AIToolsUpdatePreviewView(preview: preview, store: store)
            case .running(let items, let isStopping): running(items, isStopping: isStopping)
            case .ended(let items, let wasStopped): ended(items, wasStopped: wasStopped)
            }
        }
        .interactiveDismissDisabled(isRunning)
        .onChange(of: isRunning) { _, runs in
            if !runs, case .ended(let items, let wasStopped) = store.phase {
                announcer.announce("\(AIToolsUpdateRunText.endTitle(items, wasStopped: wasStopped)). \(AIToolsUpdateRunText.summary(items))")
            }
        }
    }

    private var isRunning: Bool {
        if case .running = store.phase { true } else { false }
    }

    private var preparing: some View {
        AIToolsUpdatePanel(title: tr("Sprawdzam, co się zmieni…"), message: nil) {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(16)
        } buttons: {
            closeButton(tr("Anuluj"))
        }
    }

    private func running(_ items: [AIToolsQueueItem], isStopping: Bool) -> some View {
        AIToolsUpdatePanel(title: AIToolsUpdateRunText.title(isStopping: isStopping), message: nil) {
            AIToolsUpdateItemList(items: items)
        } buttons: {
            Button(tr("Zatrzymaj")) { store.stop() }
                .buttonStyle(WegaSecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
                .disabled(isStopping)
        }
    }

    private func ended(_ items: [AIToolsQueueItem], wasStopped: Bool) -> some View {
        AIToolsUpdatePanel(title: AIToolsUpdateRunText.endTitle(items, wasStopped: wasStopped),
                           message: AIToolsUpdateRunText.summary(items)) {
            AIToolsUpdateItemList(items: items)
        } note: {
            if let hint = AIToolsUpdateRunText.sessionHint(items) { AIToolsUpdateSentence(hint) }
        } buttons: {
            closeButton(tr("Zamknij"))
        }
    }

    private func closeButton(_ title: String) -> some View {
        Button(title) { store.close() }
            .buttonStyle(WegaSecondaryButtonStyle())
            .keyboardShortcut(.cancelAction)
    }
}

/// The layout of every step, with the measures of `WegaConfirmationSheet`; that one has no place for
/// consents between a scrolling list and its buttons.
struct AIToolsUpdatePanel<Content: View, Note: View, Buttons: View>: View {
    let title: String
    let message: String?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let note: () -> Note
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.wega(.title3, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message)
                    .font(.wega(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            WegaCard { AIToolsUpdateScroll(content: content) }
            note()
            HStack(spacing: 8) {
                Spacer()
                buttons()
            }
        }
        .padding(18)
        .frame(width: 460)
    }
}

extension AIToolsUpdatePanel where Note == EmptyView {
    init(title: String, message: String?, @ViewBuilder content: @escaping () -> Content,
         @ViewBuilder buttons: @escaping () -> Buttons) {
        self.init(title: title, message: message, content: content, note: { EmptyView() }, buttons: buttons)
    }
}

/// As high as its content, and scrolling once that would not fit a small screen.
struct AIToolsUpdateScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @State private var contentHeight: CGFloat = 0

    private static var maxHeight: CGFloat { 440 }

    var body: some View {
        ScrollView {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(contentHeight, Self.maxHeight))
    }
}

/// A sentence that keeps a command such as `/plugin` in one piece when its line breaks.
struct AIToolsUpdateSentence: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.replacingOccurrences(of: "/plugin", with: "/\u{2060}plugin")
            .replacingOccurrences(of: "/reload-plugins", with: "/\u{2060}reload-\u{2060}plugins"))
            .font(.wega(.callout))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(text)
    }
}

/// The plugins of a run with the state of each.
struct AIToolsUpdateItemList: View {
    let items: [AIToolsQueueItem]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items, id: \.plan.identity) { item in
                row(item)
                if item.plan.identity != items.last?.plan.identity { Divider().opacity(0.3) }
            }
        }
    }

    private func row(_ item: AIToolsQueueItem) -> some View {
        let badge = AIToolsUpdateRunText.badge(item.state)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(AIToolsUpdateText.plain(item.plan.identity.name))
                    .font(.wega(.body, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if item.state == .running { ProgressView().controlSize(.small) }
                WegaBadge(label: badge.text, variant: badge.variant).fixedSize()
            }
            if let sentence = AIToolsUpdateRunText.sentence(item) { AIToolsUpdateSentence(sentence) }
        }
        .padding(12)
        .accessibilityElement(children: .combine)
    }
}
