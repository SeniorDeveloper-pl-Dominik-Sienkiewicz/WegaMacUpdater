import SwiftUI
import MacUpdaterCore

/// Only the optional Trash list is counted here. Homebrew zap has its own confirmation.
struct UninstallFileScope {
    let requested: Int
    let kept: Int
    let protected: Int

    init(items: [LeftoverItem], selection: Set<String>, targets: Set<String>) {
        let paths = Set(items.map(\.id))
        let retained = Set(items.filter { !targets.isSuperset(of: $0.coTargets) }.map(\.id))
        requested = paths.intersection(selection).subtracting(retained).count
        kept = paths.count - requested
        protected = retained.count
    }

    var summary: String {
        trf("Lista plików · do Kosza: %@ · pozostają: %@ · w tym chronione: %@",
            String(requested), String(kept), String(protected))
    }
}

struct UninstallDetailsButton: View {
    let app: ApplicationInfo
    let size: String?
    let protection: String?
    let runningState: () -> RunningApplicationResolution?
    @State private var presented = false
    @State private var state: RunningApplicationResolution?

    var body: some View {
        Button {
            state = protection == nil ? runningState() : nil
            presented = true
        } label: {
            Image(systemName: "info.circle").frame(width: 26, height: 26)
        }
        .buttonStyle(.borderless)
        .help(trf("Szczegóły: %@", app.name))
        .accessibilityLabel(trf("Szczegóły: %@", app.name))
        .popover(isPresented: $presented) {
            VStack(alignment: .leading, spacing: 10) {
                Text(app.name).font(.wega(.headline))
                Text(app.path.path).font(.wega(.footnote)).textSelection(.enabled)
                Text(size ?? tr("rozmiar nieznany")).font(.wega(.body, monospaced: true))
                Divider()
                if let protection {
                    Label(protection, systemImage: "lock")
                } else {
                    if let note = UninstallDialog.runningNote(for: state, route: nil) {
                        Label(note, systemImage: "exclamationmark.circle")
                    } else if case .notRunning = state {
                        Label(tr("Aplikacja jest zamknięta"), systemImage: "checkmark.circle")
                    }
                    Text(tr("Wybierz aplikację i otwórz przegląd, żeby sprawdzić pliki. Dane użytkownika domyślnie pozostają na dysku."))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.wega(.callout))
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 310, alignment: .leading)
            .padding(16)
        }
    }
}
