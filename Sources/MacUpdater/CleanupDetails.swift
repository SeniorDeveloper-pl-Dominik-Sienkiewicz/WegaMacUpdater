import SwiftUI
import MacUpdaterCore

struct CleanupDetails: View {
    let selection: CleanupSelection
    let page: CleanupPage
    let report: CleanupReport?
    @ObservedObject var review: CleanupFileReviewStore
    let home: URL
    let mapEnabled: Bool
    @State private var showsSelection = false
    @Binding var space: CleanupSpaceChange
    @State private var request = UUID()
    @State private var measuring = true

    enum Results {
        case tools(CleanupReport, mapEnabled: Bool)
        case files([ReviewedCleanupFile])
    }

    static func items(selection: CleanupSelection, page: CleanupPage, results: Results?, home: URL) -> [CleanupReviewItem] {
        guard selection.pill == page.pill else { return [] }
        switch (page, results) {
        case (.tools, .tools(let report, let mapEnabled)):
            return CleanupReviewList.findings(selected: selection, in: report, home: home, mapEnabled: mapEnabled)
                .map { CleanupReviewItem(finding: $0, home: home) }
        case (.installers, .files(let files)), (.xcode, .files(let files)):
            return CleanupReviewList.files(selected: selection, in: files).map { CleanupReviewItem(file: $0, home: home) }
        default: return []
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button(tr("Szczegóły zaznaczenia")) { showsSelection = true }
                    .popover(isPresented: $showsSelection) { preview }
                Spacer()
                Text(reading).monospacedDigit()
                Button {
                    measuring = true
                    request = UUID()
                } label: {
                    Label(tr("Sprawdź miejsce ponownie"), systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                }
                .help(tr("Sprawdź miejsce ponownie"))
                .disabled(measuring)
            }
            Text(tr("Rozmiary są szacunkowe. Zmiana wolnego miejsca od pierwszego pomiaru obejmuje też inne aplikacje."))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.wega(.footnote))
        .padding(.horizontal, WegaLayout.listGutter)
        .padding(.top, 8)
        .onChange(of: page) { showsSelection = false }
        .task(id: request) {
            let bytes = await Task.detached(priority: .utility) { [home] in DiskResourceProbe.availableBytes(at: home) }.value
            guard !Task.isCancelled else { return }
            space.record(bytes)
            measuring = false
        }
    }

    private var reading: String {
        if measuring { return tr("Sprawdzam wolne miejsce…") }
        guard let available = space.available else { return tr("Pomiar miejsca niedostępny") }
        let current = trf("Wolne na dysku domowym: %@", InstallerReviewSummary.sizeText(available))
        guard let delta = space.delta else { return current }
        let sign = delta > 0 ? "+" : ""
        return current + " (" + sign + InstallerReviewSummary.sizeText(delta) + ")"
    }

    private var preview: some View {
        let results: Results? = page == .tools
            ? report.map { .tools($0, mapEnabled: mapEnabled) }
            : review.files.map { .files($0) }
        let items = Self.items(selection: selection, page: page, results: results, home: home)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(page.pill.title).font(.wega(.headline))
                if items.isEmpty {
                    Text(tr("Nie zaznaczono pozycji w tej kategorii."))
                }
                ForEach(items) { item in
                    Divider()
                    CleanupReviewRow(item: item)
                }
            }
            .padding(16)
        }
        .frame(width: 440, height: 320)
    }
}
