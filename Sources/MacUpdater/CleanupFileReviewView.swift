import AppKit
import SwiftUI
import MacUpdaterCore

enum CleanupPage: CaseIterable {
    case tools, installers, xcode

    /// The pill that shows this page; its title is the page's name.
    var pill: CleanupPill {
        switch self {
        case .tools: .tools
        case .installers: .installers
        case .xcode: .xcode
        }
    }
}

struct CleanupFileReviewView: View {
    let page: CleanupPage
    let search: String
    /// Shown as `~` in the rows' paths.
    let home: URL
    @ObservedObject var store: CleanupFileReviewStore
    @Binding var selection: CleanupSelection
    @State private var showsRuntimes = false
    @State private var order = CleanupFileOrder.largest

    var body: some View {
        Group {
            if page == .xcode {
                xcodeReview
            } else {
                CleanupInstallerReviewView(store: store, home: home, selection: $selection)
            }
        }
        .sheet(isPresented: $showsRuntimes) { SimulatorRuntimeReviewView(store: store) }
        .wegaAttention(store.error != nil || CleanupBatchLines(files: store.batchResult).stopped != nil || showsRuntimes)
    }

    private var xcodeReview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { store.scan(.xcode) } label: { Label(tr("Skanuj"), systemImage: "magnifyingglass") }
                Button { showsRuntimes = true } label: {
                    Label(tr("Środowiska symulatorów"), systemImage: "iphone")
                }
                Spacer()
                CleanupFileSortPicker(order: $order)
            }
            .disabled(store.phase != .idle)
            CleanupFileReviewStatus(store: store)
            if let files = store.files {
                results(files)
            } else if !store.scanCancelled && store.phase == .idle && store.error == nil {
                Text(tr("Skan pokaże dane kompilacji projektów i archiwa wydań ze standardowych folderów Xcode."))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func results(_ files: [ReviewedCleanupFile]) -> some View {
        let visible = order.visibleFiles(files, search: search)
        if files.isEmpty {
            EmptyHero(title: tr("Czysto! Nic tu po mnie."), message: tr("Nie znaleziono danych projektów ani archiwów Xcode."), compact: true)
        } else if visible.isEmpty {
            Text(tr("Brak pasujących pozycji.")).foregroundStyle(.secondary)
        } else {
            List {
                let projects = visible.filter { if case .xcode(let item) = $0 { item.kind == .derivedData } else { false } }
                let archives = visible.filter { if case .xcode(let item) = $0 { item.kind == .archive } else { false } }
                if !projects.isEmpty {
                    Section(tr("Dane kompilacji projektów (DerivedData)")) { ForEach(projects) { row($0) } }
                }
                if !archives.isEmpty {
                    Section(tr("Archiwa wydań (.xcarchive)")) { ForEach(archives) { row($0) } }
                }
            }
            .listStyle(.inset)
        }
    }

    private func row(_ file: ReviewedCleanupFile) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                WegaFamilyRow(
                    icon: file.isArchive ? "archivebox" : "hammer", title: file.name,
                    detail: CleanupReportRenderer.tildePath(file.id.path, home: home),
                    value: file.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? tr("rozmiar nieznany"),
                    state: isChosen(file) ? .selected : .normal,
                    isChosen: circle(for: file)
                )
                Text(file.modified, format: .dateTime.year().month().day().hour().minute())
                    .font(.wega(.footnote)).foregroundStyle(.secondary)
                    .padding(.leading, 8)
                if file.isDerivedData && !file.canTrash {
                    Text(tr("Tylko podgląd: dane są świeże lub nie udało się potwierdzić, że można je usunąć."))
                        .font(.wega(.footnote)).foregroundStyle(.secondary)
                        .padding(.leading, 8)
                }
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.id]) } label: {
                Image(systemName: "folder")
            }
            .help(tr("Pokaż w Finderze")).accessibilityLabel(trf("Pokaż w Finderze: %@", file.name))
        }
        .buttonStyle(.borderless)
        .disabled(store.phase != .idle)
    }

    private func isChosen(_ file: ReviewedCleanupFile) -> Bool {
        selection.isSelected(file.id.path)
    }

    /// The circle, only on a file `CleanupSelection` lets the user tick.
    private func circle(for file: ReviewedCleanupFile) -> Binding<Bool>? {
        guard let item = CleanupSelection.item(id: file.id, bytes: file.bytes, canTrash: file.canTrash) else { return nil }
        return Binding(get: { selection.isSelected(item.id) }, set: { _ in selection.toggle(item.id) })
    }
}

private extension ReviewedCleanupFile {
    var isArchive: Bool {
        if case .xcode(let item) = self { item.kind == .archive } else { false }
    }

    var isDerivedData: Bool {
        if case .xcode(let item) = self { item.kind == .derivedData } else { false }
    }
}

struct CleanupFileSortPicker: View {
    @Binding var order: CleanupFileOrder

    var body: some View {
        Picker(tr("Sortowanie"), selection: $order) {
            Text(tr("Największe najpierw")).tag(CleanupFileOrder.largest)
            Text(tr("Najstarsze najpierw")).tag(CleanupFileOrder.oldest)
        }
        .labelsHidden()
        .fixedSize()
    }
}

struct CleanupFileReviewStatus: View {
    @ObservedObject var store: CleanupFileReviewStore

    @ViewBuilder var body: some View {
        let batch = CleanupBatchLines(files: store.batchResult)
        if let error = store.error { ErrorBanner(message: error) }
        if let stopped = batch.stopped { ErrorBanner(message: stopped) }
        if let removed = batch.removed { CleanupBatchRemovedLine(text: removed) }
        if let name = store.movedName {
            Label(trf("Przeniesiono do Kosza: %@", name), systemImage: "checkmark.circle")
                .font(.wega(.subheadline))
        }
        if store.phase != .idle {
            HStack {
                ProgressView().controlSize(.small)
                Text(store.phase == .scanning ? tr("Skanuję…") : tr("Usuwam…"))
                if store.phase == .scanning {
                    Button(tr("Anuluj")) { store.cancelScan() }
                }
            }
        }
        if store.scanCancelled {
            Text(tr("Skan anulowany. Możesz ponowić skan.")).foregroundStyle(.secondary)
        }
    }
}
