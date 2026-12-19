import SwiftUI
import MacUpdaterCore

struct UpdateRunActivityView: View {
    @ObservedObject var scan: ScanStore

    var body: some View {
        let activity = UpdateRunActivity(board: scan.runBoard, progress: scan.upgradeProgress,
                                         isStopping: scan.updateInterruption.isRequested,
                                         isCheckingResult: scan.isRefreshing)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text(activity.phase.title).font(.wega(.headline))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            Text(trf("Zakończone operacje instalacji: %@ z %@", "\(activity.completedCount)", "\(activity.totalCount)"))
                .font(.wega(.caption)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if scan.waitingForAuthorization {
                Label(tr("Czekam na autoryzację App Store"), systemImage: "lock")
            }
            if let token = activity.knownDownloadToken {
                Label(token, systemImage: "arrow.down.circle")
                    .font(.wega(.caption)).foregroundStyle(.secondary)
            }
            if !activity.activeItems.isEmpty || !activity.checkingItems.isEmpty || !activity.rollingBackItems.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if !activity.activeItems.isEmpty {
                            items(activity.activeItems, heading: tr("Aktywne operacje i partie"))
                        }
                        if !activity.rollingBackItems.isEmpty {
                            items(activity.rollingBackItems, heading: tr("Trwa przywracanie kopii"))
                        }
                        if !activity.checkingItems.isEmpty {
                            items(activity.checkingItems, heading: tr("Oczekują na potwierdzenie wyniku"))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: scan.showLog ? 52 : 88)
            }
            counts(activity)
        }
        .padding(12)
        .background(Color.wegaCardSurface, in: RoundedRectangle(cornerRadius: WegaLayout.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: WegaLayout.cardRadius).strokeBorder(Color.wegaHairline)
        }
        .accessibilityElement(children: .contain)
    }

    private func items(_ items: [OutdatedItem], heading: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(heading).font(.wega(.subheadline, weight: .semibold))
            Text(items.map(\.name).joined(separator: ", "))
                .font(.wega(.callout))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func counts(_ activity: UpdateRunActivity) -> some View {
        let labels = [
            trf("Oczekujące: %@", "\(activity.waitingCount)"),
            activity.notStartedCount > 0 ? trf("Nierozpoczęte: %@", "\(activity.notStartedCount)") : nil,
            activity.heldCount > 0 ? trf("Wstrzymane (hasło): %@", "\(activity.heldCount)") : nil,
            activity.failedCount > 0 ? trf("Nieudane: %@", "\(activity.failedCount)") : nil
        ].compactMap { $0 }
        return Text(labels.joined(separator: " · "))
            .font(.wega(.caption))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
