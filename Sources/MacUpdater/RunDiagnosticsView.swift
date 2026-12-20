import MacUpdaterCore
import SwiftUI

struct RunDiagnosticsView: View {
    let report: RunDiagnostics
    @State private var expanded = false
    @State private var outcome: String?
    @State private var failed = false

    var body: some View {
        WegaDisclosure(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Liczę każdy problem raz na przebieg. Wyróżniam problemy z co najmniej dwóch przebiegów. Raport zawiera tylko liczniki."))
                if report.recurring.isEmpty {
                    Text(tr("Nie znalazłam powtarzających się problemów.")).foregroundStyle(.secondary)
                }
                ForEach(RunDiagnostics.Issue.allCases, id: \.self) { issue in
                    if let count = report.counts[issue] {
                        LabeledContent(title(issue), value: String(count))
                        if report.recurring.contains(issue) {
                            Label(tr("Powtarzający się problem"), systemImage: "arrow.triangle.2.circlepath")
                                .font(.wega(.footnote, weight: .semibold))
                        }
                    }
                }
                Button(tr("Zapisz anonimowy raport…")) { export() }
                if let outcome { Text(outcome) }
            }
            .font(.wega(.subheadline))
        } label: {
            Label(tr("Centrum diagnostyczne aktualizacji"), systemImage: "stethoscope")
        }
        .wegaAttention(failed)
    }

    private func title(_ issue: RunDiagnostics.Issue) -> String {
        switch issue {
        case .permission: tr("Brak uprawnienia do zarządzania aplikacjami")
        case .publisher: tr("Rozbieżność podpisu wydawcy")
        case .execution: tr("Błąd wykonania aktualizacji")
        case .stillOutdated: tr("Wersja nadal nieaktualna")
        case .restored: tr("Automatyczne przywrócenie wersji")
        case .restoreFailed: tr("Nieudane przywracanie po aktualizacji")
        case .unconfirmed: tr("Brak potwierdzenia po instalacji")
        }
    }

    private func export() {
        failed = false
        outcome = nil
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "wega-counts.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try DiagnosticsExportController.writeAtomically(Data(report.text.utf8), to: url)
            outcome = tr("Zapisałam raport z licznikami.")
        } catch {
            failed = true
            let reference = UUID().uuidString
            WegaLog.error(.app, "Anonymous report export failed", detail: LogDetail(fields: [
                .init(key: "requestId", value: reference),
                .init(key: "code", value: String((error as NSError).code)),
            ], output: nil))
            outcome = trf("Nie mogłam zapisać raportu. Sprawdź uprawnienia do zapisu. Kod %@", reference)
        }
    }
}
