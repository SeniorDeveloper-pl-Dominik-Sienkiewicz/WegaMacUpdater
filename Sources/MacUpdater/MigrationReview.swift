import SwiftUI
import MacUpdaterCore

struct MigrationReview {
    let app: ApplicationInfo
    let correlation: CaskPublisherCorrelation

    var confidence: CaskMatchConfidence {
        guard let provenance = app.caskMatchProvenance else { return CaskMatchScorer.unmatched }
        return CaskMatchScorer.score(
            provenance: provenance,
            installedAppTeamID: correlation.installedAppTeamID,
            caskExpectedTeamID: correlation.caskExpectedTeamID
        )
    }

    var isBlocked: Bool {
        MigrationAutoTakeover.decide(confidence) == .blocked
    }

    @MainActor func open(in store: MigrationStore) {
        store.confirmingApp = app
    }

    @MainActor func canConfirm(in store: MigrationStore) -> Bool {
        guard !isBlocked, store.status == .results, store.confirmingApp == app, store.migrating == nil,
              store.duplicateBusyKey == nil, !app.isManagedByBrew, !app.isManagedByMas,
              (store.publisherCorrelations[app.id] ?? .unknown) == correlation else { return false }
        return MigrationPlanner.matchable(candidates: store.candidates, migrated: store.migrated).contains(app)
    }

    @MainActor func confirm(in store: MigrationStore) -> ApplicationInfo? {
        guard canConfirm(in: store) else { return nil }
        store.confirmingApp = nil
        return app
    }
}

struct MigrationReviewDetails: View {
    let app: ApplicationInfo
    let correlation: CaskPublisherCorrelation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                AppIcon(path: app.path, size: 28)
                VStack(alignment: .leading) {
                    Text(app.name).font(.wega(.body, weight: .semibold))
                    Text(app.path.path).font(.wega(.footnote)).foregroundStyle(.secondary)
                        .lineLimit(2).truncationMode(.middle).help(app.path.path)
                }
            }
            Divider()
            LabeledContent(tr("Obecne zarządzanie"), value: tr("Instalacja ręczna"))
            if let token = app.caskToken {
                LabeledContent(tr("Po przeniesieniu"), value: "Homebrew · " + token)
                if correlation.isPublisherMismatch, let current = correlation.installedAppTeamID,
                   let expected = correlation.caskExpectedTeamID {
                    LabeledContent(tr("Identyfikatory wydawców"), value: current + " → " + expected)
                } else if MigrationReview(app: app, correlation: correlation).confidence == .medium {
                    Label(tr("Dopasowanie po nazwie. Sprawdź paczkę przed przeniesieniem."),
                          systemImage: "questionmark.circle")
                        .foregroundStyle(Color.wegaHoney)
                }
                Text(tr("Po przeniesieniu za kolejne aktualizacje odpowiada Homebrew."))
                    .font(.wega(.callout))
                Text(tr("Polecenie:"))
                    .font(.wega(.subheadline, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("brew install --cask --force \(token)")
                    .font(.wega(.callout, monospaced: true))
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
