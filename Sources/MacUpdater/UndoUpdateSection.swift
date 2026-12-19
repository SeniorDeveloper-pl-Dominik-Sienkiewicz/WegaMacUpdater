import SwiftUI
import MacUpdaterCore

/// LT-01 — the updates the user can still take back: every committed upgrade whose
/// pre-upgrade snapshot is inside the retention window, newest first. This is the row the
/// whole journal exists for: "nowa wersja psuje mój workflow" gets a button, not a
/// support ticket.
struct UndoUpdateSection: View {
    let items: [UndoableUpdate]
    let busyToken: String?
    let onUndo: (UndoableUpdate) -> Void

    var body: some View {
        WegaCard(padded: false) {
            WegaCardHeader(
                icon: "arrow.uturn.backward.circle",
                title: tr("Cofnij aktualizację"),
                count: items.count,
                caption: tr("Kopie sprzed aktualizacji są trzymane przez 7 dni — w tym czasie możesz wrócić do poprzedniej wersji. Wega przypnie przywróconą wersję, żeby nie proponować jej od razu ponownie.")
            )
            ForEach(items) { item in
                let name = Self.displayName(of: item)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        WegaFamilyRow(
                            icon: "arrow.uturn.backward",
                            title: name,
                            detail: subtitle(for: item),
                            value: Self.tokenLabel(for: item)
                        )
                        if busyToken == item.token {
                            ProgressView().controlSize(.small)
                        } else {
                            Button(tr("Cofnij")) { onUndo(item) }
                                .buttonStyle(WegaSecondaryButtonStyle())
                                .controlSize(.small)
                                .disabled(busyToken != nil)
                        }
                    }
                    RollbackScopeNotice(scope: item.rollbackScope, compact: true)
                        .padding(.leading, 56)
                        .padding(.bottom, 6)
                }
                .padding(.horizontal, 6)
                .overlay(alignment: .bottom) {
                    if item.id != items.last?.id { Divider().opacity(0.4).padding(.leading, 48) }
                }
            }
        }
    }

    static func displayName(of item: UndoableUpdate) -> String {
        CaskDisplayName.name(token: item.token, appPath: URL(fileURLWithPath: item.appPath))
    }

    /// The cask token, shown only when it says something the app's name does not.
    static func tokenLabel(for item: UndoableUpdate) -> String? {
        item.token == displayName(of: item) ? nil : item.token
    }

    private func subtitle(for item: UndoableUpdate) -> String {
        let restored = item.restoredVersion.map { trf("przywróci wersję %@", "\($0)") }
            ?? tr("przywróci poprzednią wersję")
        return trf("%@ · zaktualizowano %@ · kopia do %@",
                   restored,
                   item.updatedAt.formatted(date: .abbreviated, time: .shortened),
                   item.expiresAt.formatted(date: .abbreviated, time: .shortened))
    }
}
