import SwiftUI
import MacUpdaterCore

struct UpdateReviewSummaryView: View {
    @ObservedObject var scan: ScanStore
    let targets: [OutdatedItem]
    let replacements: [QueuedCaskReplacement]
    let filter: UpdateFilter

    private var summary: UpdateReviewSummary {
        let now = Date()
        return UpdateReviewSummary(rows: targets.map { item in
            let replacement = replacements.first { $0.key == item.key }
            let isCask = item.kind == .cask
            let path = replacement?.app.path.path ?? scan.caskIconPaths[item.name]?.path
            return UpdateReviewSummary.Row(
                key: item.key,
                size: isCask ? scan.caskSizes[item.name] : nil,
                protection: protection(for: item, replacement: replacement),
                hasPriorBackup: isCask && UpdateReviewSummary.hasPriorBackup(
                    token: item.name, appPath: path, updates: scan.undoableUpdates, now: now),
                mayNeedRestart: isCask && (path != nil || scan.caskProfiles[item.name]?.contains(.app) == true),
                mayNeedAuthorization: item.kind == .appStore
                    || (isCask && scan.caskProfiles[item.name]?.mayRequireAdminPassword != false),
                takeover: replacement?.ownsInstallation == false
            )
        })
    }

    var body: some View {
        let review = summary
        let handOffCount = scan.handOffCount(for: filter)
        VStack(alignment: .leading, spacing: 12) {
            WegaCard {
                VStack(alignment: .leading, spacing: 8) {
                    metric("arrow.down.circle", tr("Pobieranie"), downloadText(review))
                    if review.unknownDownloadCount > 0 {
                        Text(trf("Pozycje bez znanego rozmiaru: %@", "\(review.unknownDownloadCount)"))
                            .foregroundStyle(.secondary)
                    }
                    if scan.probingSizes {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(tr("Sprawdzam rozmiary pobrań…")).font(.wega(.subheadline)).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    metric("shield.lefthalf.filled", tr("Planowane kopie aplikacji"), "\(review.plannedBackupCount)")
                    if review.pendingBackupCount > 0 {
                        metric("hourglass", tr("Ochrona w trakcie sprawdzania"), "\(review.pendingBackupCount)")
                    }
                    if review.unprotectedCount > 0 {
                        metric("shield.slash", tr("Bez ochrony cofnięciem"), "\(review.unprotectedCount)")
                    }
                    if review.priorBackupCount > 0 {
                        metric("clock.arrow.circlepath", tr("Istniejące kopie poprzednich wersji"), "\(review.priorBackupCount)")
                    }
                    Text(tr("Planowana kopia powstanie przed instalacją, jeśli sprawdzenie ochrony na to pozwoli."))
                        .foregroundStyle(.secondary)
                    if includesDocker {
                        RollbackScopeNotice(scope: .dockerAppBundleOnly)
                    }
                    Divider()
                    metric("checkmark.circle", tr("Aktualizacje wykonywane przez Wegę"), "\(review.targetCount)")
                    metric("arrow.up.right.square", tr("Oddzielne kroki u producenta w tym widoku"), "\(handOffCount)")
                    if review.takeoverCount > 0 {
                        metric("arrow.right.arrow.left", tr("Przejęcia przez Homebrew w planie"), "\(review.takeoverCount)")
                    }
                    if review.restartCount > 0 {
                        metric("arrow.clockwise", tr("Możliwy restart aplikacji"), "\(review.restartCount)")
                    }
                    if review.authorizationCount > 0 {
                        metric("key", tr("Możliwa autoryzacja administratora"), "\(review.authorizationCount)")
                    }
                }
                .font(.wega(.subheadline))
                .padding(WegaLayout.cardPadding)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var includesDocker: Bool {
        targets.contains { $0.kind == .cask && DockerDesktopUpdatePolicy.isDocker(token: $0.name) }
            || scan.manualUpdates(for: filter).contains { DockerDesktopUpdatePolicy.isDocker($0) }
    }

    private func protection(
        for item: OutdatedItem, replacement: QueuedCaskReplacement?
    ) -> UpdateReviewSummary.Protection {
        guard item.kind == .cask else { return .unavailable }
        if replacement != nil, let profile = scan.caskProfiles[item.name] {
            return RollbackProtection.evaluate(profile: profile) == .protected ? .planned : .unavailable
        }
        if let verdict = scan.caskProtection[item.name] {
            return verdict == .protected ? .planned : .unavailable
        }
        return scan.caskProtectionResolved.contains(item.name) ? .unavailable : .checking
    }

    private func downloadText(_ review: UpdateReviewSummary) -> String {
        guard review.knownDownloadCount > 0, let bytes = review.knownBytes else {
            return tr("Łączny rozmiar nieznany")
        }
        let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        return review.unknownDownloadCount == 0 ? formatted : trf("Znane pobrania: %@", formatted)
    }

    private func metric(_ symbol: String, _ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(label, systemImage: symbol)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
