import SwiftUI
import MacUpdaterCore

struct UpdateRunFollowUp: View {
    @ObservedObject var scan: ScanStore
    let report: UpdateRunReport
    let filter: UpdateFilter
    @State private var selected = Set<String>()

    var body: some View {
        let candidates = scan.retryCandidates(for: filter)
        let keys = candidates.map(\.key)
        HStack(spacing: 10) {
            if report.holdsAttention || !scan.lastScanComplete {
                Button(tr("Sprawdź ponownie")) { scan.startCheck() }
                    .disabled(!scan.canStartCheck || scan.manualBusy != nil)
            }
            Spacer(minLength: 0)
            if !candidates.isEmpty {
                Menu(tr("Wybierz do ponowienia")) {
                    ForEach(candidates) { item in
                        Toggle(item.name, isOn: Binding(
                            get: { selected.contains(item.key) },
                            set: { include in
                                if include { selected.insert(item.key) } else { selected.remove(item.key) }
                            }
                        ))
                    }
                }
                .fixedSize()
                ReviewActionButton(title: trf("Przejrzyj ponowienie (%@)", "\(selected.count)")) {
                    if scan.makeRetryReview(selected, for: filter) != nil { scan.showPlanPreview = true }
                }
                .disabled(selected.isEmpty || !scan.canStartCheck || scan.manualBusy != nil || scan.reservedReviewID != nil)
            }
        }
        .padding(.horizontal, WegaLayout.listGutter)
        .padding(.vertical, 8)
        .onChange(of: keys, initial: true) { _, available in selected = Set(available) }
    }
}
