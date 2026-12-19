import SwiftUI
import MacUpdaterCore

struct UpdateResultsHeader: View {
    let presentation: UpdateBandPresentation
    let sourceReports: ScanSourceReports
    let scanButton: ScanRoundButton
    var recoveryTitle: String?
    @State private var showsSources = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(recoveryTitle ?? presentation.resultsHeadline)
                    .font(.wega(.title2, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if let timestamp = presentation.freshnessText {
                        Text(timestamp)
                            .foregroundStyle(presentation.freshnessIsExplicit ? Color.wegaToffee : Color.secondary)
                    }
                    if recoveryTitle == nil {
                        Label(presentation.incompleteNote == nil ? tr("Skan pełny") : tr("Skan niepełny"),
                              systemImage: presentation.incompleteNote == nil ? "checkmark.circle" : "exclamationmark.triangle")
                            .foregroundStyle(presentation.incompleteNote == nil ? Color.wegaSuccess : Color.wegaCaramel)
                    }
                }
                .font(.wega(.caption))
                if recoveryTitle == nil, presentation.incompleteNote != nil,
                   let note = SourceCommunication.failureNote(sourceReports) {
                    Text(note)
                        .font(.wega(.callout))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Button {
                showsSources.toggle()
            } label: {
                Label(tr("Źródła"), systemImage: "list.bullet.rectangle")
            }
            .buttonStyle(WegaSecondaryButtonStyle())
            .help(tr("Źródła i czas ostatniego sprawdzenia"))
            .popover(isPresented: $showsSources, arrowEdge: .bottom) {
                UpdateSourceDetails(timestamp: presentation.freshnessText, catalogNote: presentation.catalogNote, reports: sourceReports)
                    .padding(16)
                    .frame(width: 350, alignment: .leading)
            }
            scanButton
        }
        .padding(12)
        .background(Color.wegaCardSurface, in: RoundedRectangle(cornerRadius: WegaLayout.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: WegaLayout.cardRadius)
                .strokeBorder(Color.wegaHairline)
        }
        .accessibilityElement(children: .contain)
    }
}

struct UpdateSourceDetails: View {
    let timestamp: String?
    let catalogNote: String?
    let reports: ScanSourceReports

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Źródła i czas ostatniego sprawdzenia"))
                .font(.wega(.headline))
            if let timestamp {
                Text(timestamp).foregroundStyle(.secondary)
            }
            source("Homebrew", report: reports.brew)
            source("Mac App Store", report: reports.mas)
            source("npm", report: reports.npm)
            source(SourceCommunication.readyName(.manual), report: reports.manual)
            source(tr("Katalog Homebrew"), report: reports.brewMetadata)
            if let note = catalogNote {
                Text(note).foregroundStyle(.secondary)
            }
        }
        .font(.wega(.callout))

    }

    private func source(_ name: String, report: ScanSourceReport?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.wega(.callout, weight: .semibold))
                Spacer()
                Text(status(report?.outcome))
                    .foregroundStyle(report?.didFail == true ? Color.wegaDanger : Color.secondary)
            }
            if let error = report?.error {
                Text(error).font(.wega(.caption)).foregroundStyle(Color.wegaDanger)
            }
        }
    }

    private func status(_ outcome: SourceCheckOutcome?) -> String {
        switch outcome {
        case .succeeded: tr("Sprawdzono bez błędów")
        case .notInstalled: tr("Brak narzędzia")
        case .failed: tr("Nie udało się sprawdzić")
        case nil: tr("Brak wyniku")
        }
    }
}
