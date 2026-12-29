import SwiftUI
import MacUpdaterCore

@MainActor
private final class PaletteFocus {
    weak var window: NSWindow?
    weak var responder: NSResponder?
    weak var field: NSView?

    func capture(_ window: NSWindow) {
        responder = window.firstResponder
        field = (responder as? NSTextView)?.delegate as? NSView
    }

    func restore() {
        guard let window else { return }
        if let field, field.window === window, window.makeFirstResponder(field) { return }
        if let view = responder as? NSView, view.window === window, window.makeFirstResponder(view) { return }
        if let first = window.initialFirstResponder { window.makeFirstResponder(first) }
    }
}

struct CommandPalettePresenter: ViewModifier {
    @Binding var selection: SidebarSelection
    let aiToolsVisible: Bool
    @EnvironmentObject private var scan: ScanStore
    @EnvironmentObject private var cleanup: CleanupStore
    @EnvironmentObject private var commandCenter: WegaCommandCenter
    @State private var visible = false
    @State private var focus = PaletteFocus()
    @State private var pending: PaletteCommand?

    func body(content: Content) -> some View {
        content
            .background { HostingWindowReader { [focus] in focus.window = $0 }.frame(width: 0, height: 0) }
            .onReceive(commandCenter.paletteRequests) { window in
                guard !visible, window === focus.window else { return }
                focus.capture(window)
                visible = true
            }
            .sheet(isPresented: $visible, onDismiss: finish) {
                CommandPaletteView(aiToolsVisible: aiToolsVisible, onSelect: { command in
                    pending = command
                    visible = false
                }, onCancel: { visible = false })
            }
    }

    private func finish() {
        defer { pending = nil }
        guard let pending, PaletteAvailability(scan: scan, cleanup: cleanup).allows(pending) else {
            focus.restore()
            return
        }
        switch pending {
        case .scan:
            selection = .updates(.all)
            scan.startCheck()
        case .show(let destination):
            selection = destination
        case .duplicates:
            cleanup.duplicateReviewRequest = UUID()
            selection = .cleanup
        }
    }
}

private extension PaletteAvailability {
    @MainActor init(scan: ScanStore, cleanup: CleanupStore) {
        let state = GuideScanState(scan: scan, agentBusy: MenuBarAgent.shared.checkInProgress)
        let blocked = scan.reservedReviewID != nil || scan.manualBusy != nil || scan.hasStartupRecoveryNotice || !scan.heldForPasswordKeys.isEmpty
        self.init(canStartCheck: state.canScan, reviewPending: blocked,
                  cleanupIdle: cleanup.phase == .idle)
    }
}

struct CommandPaletteView: View {
    let onSelect: (PaletteCommand) -> Void
    let onCancel: () -> Void
    @EnvironmentObject private var scan: ScanStore
    @EnvironmentObject private var cleanup: CleanupStore
    @State private var cursor: PaletteCursor

    init(aiToolsVisible: Bool, onSelect: @escaping (PaletteCommand) -> Void, onCancel: @escaping () -> Void) {
        self.onSelect = onSelect
        self.onCancel = onCancel
        _cursor = State(initialValue: PaletteCursor(aiToolsVisible: aiToolsVisible))
    }

    var body: some View {
        let availability = PaletteAvailability(scan: scan, cleanup: cleanup)
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                PaletteSearchField(cursor: $cursor, onSubmit: {
                    if let command = cursor.selected, availability.allows(command) { onSelect(command) }
                }, onCancel: onCancel)
                Button(tr("Anuluj"), action: onCancel).keyboardShortcut(.cancelAction)
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 3) {
                        if cursor.results.isEmpty {
                            Text(tr("Brak pasujących poleceń")).foregroundStyle(.secondary).padding()
                        }
                        ForEach(cursor.results, id: \.self) { command in
                            row(command).disabled(!availability.allows(command))
                        }
                    }
                }
                .onChange(of: cursor.selected) { _, choice in
                    if let choice { proxy.scrollTo(choice) }
                }
            }
        }
        .padding(18)
        .frame(width: 500, height: 390)
        .accessibilityLabel(tr("Paleta poleceń"))
    }

    private func row(_ command: PaletteCommand) -> some View {
        let selected = cursor.selected == command
        return Button { onSelect(command) } label: {
            HStack {
                Label(command.title, systemImage: command.symbol)
                Spacer()
                if selected { Image(systemName: "return").accessibilityHidden(true) }
            }
            .padding(9)
            .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// AppKit's field editor consumes arrow keys before SwiftUI key handlers.
private struct PaletteSearchField: NSViewRepresentable {
    @Binding var cursor: PaletteCursor
    let onSubmit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.placeholderString = tr("Wyszukaj polecenie…")
        field.isBordered = false
        field.drawsBackground = false
        field.font = .preferredFont(forTextStyle: .title3)
        field.usesSingleLineMode = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        DispatchQueue.main.async { [weak field] in
            guard let field else { return }
            field.window?.makeFirstResponder(field)
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.search = self
        if field.stringValue != cursor.query { field.stringValue = cursor.query }
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var search: PaletteSearchField

        init(_ search: PaletteSearchField) { self.search = search }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            search.cursor.query = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): search.cursor.move(by: -1)
            case #selector(NSResponder.moveDown(_:)): search.cursor.move(by: 1)
            case #selector(NSResponder.insertNewline(_:)): search.onSubmit()
            case #selector(NSResponder.cancelOperation(_:)): search.onCancel()
            default: return false
            }
            return true
        }
    }
}
