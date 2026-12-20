import MacUpdaterCore
import SwiftUI

struct UpdatePreflightPanel: View {
    let review: UpdateReview
    let sizes: [String: DownloadSizeProbeResult]
    @State private var measurement: DownloadResourcePreflight.Measurement?
    @State private var revision = 0

    var body: some View {
        let tokens = review.targets.filter { $0.kind == .cask }.map(\.name)
        if !tokens.isEmpty {
            let paths = review.paths.merging(review.replacements.map { ($0.token, $0.app.path) }) { _, path in path }
            let urls = tokens.compactMap { paths[$0] }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(tr("Warunki pobierania aplikacji Homebrew"), systemImage: "internaldrive")
                        .font(.wega(.headline))
                    Spacer()
                    Button(tr("Sprawdź ponownie")) { revision += 1 }
                        .disabled(measurement == nil)
                }
                if let measurement {
                    let report = measurement.forecast(tokens: tokens, sizes: sizes)
                    Text(trf("Szacuję %@ na pobranie, rozpakowanie, kopie i zapas. Dostępne miejsce to %@.",
                             bytes(report.requiredBytes), report.availableBytes.map(bytes) ?? "—"))
                    Text(trf("Kopie zajmą około %@. Liczba pobrań o nieznanym rozmiarze wynosi %@.",
                             bytes(report.snapshotBytes), "\(report.estimatedDownloads)"))
                    if urls.count < tokens.count {
                        Text(tr("Dla części pozycji nie znam ścieżki kopii. Może być potrzebne więcej miejsca."))
                    }
                    ForEach(Array(report.reasons.enumerated()), id: \.offset) { _, reason in
                        Label(reason.localizedMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.wegaCaramel)
                    }
                    Text(tr("Przed pobraniem sprawdzę warunki ponownie."))
                        .foregroundStyle(.secondary)
                } else {
                    Text(tr("Sprawdzam miejsce, sieć i zasilanie…"))
                }
            }
            .font(.wega(.subheadline))
            .task(id: revision) {
                measurement = nil
                let result = await DownloadResourcePreflight.measure(appURLs: urls)
                guard !Task.isCancelled else { return }
                measurement = result
            }
        }
    }

    private func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}
