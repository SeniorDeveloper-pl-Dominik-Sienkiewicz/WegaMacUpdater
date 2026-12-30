import AppKit
import MacUpdaterCore
import Observation
import SwiftUI

/// The list of the card: it edits `UserDefaults` through `AIToolsProjectFolders`. A changed list makes
/// the skills be read again, once their page was opened.
@MainActor
@Observable
final class AIToolsProjectFoldersModel {
    private(set) var folders: [URL] = []
    private(set) var rejection: CleanupProjectRootRejection?

    private let defaults: UserDefaults
    private let protectedLocations: ProtectedLocationGuard

    init(defaults: UserDefaults = .standard, protectedLocations: ProtectedLocationGuard? = nil) {
        self.defaults = defaults
        self.protectedLocations = protectedLocations ?? ProtectedLocationGuard(
            home: FileManager.default.homeDirectoryForCurrentUser, mounts: LiveMountTable()
        )
        reload()
    }

    func add(_ url: URL, rereading sources: AIToolsSourcesStore?) {
        rejection = AIToolsProjectFolders.add(url, to: defaults, protectedLocations: protectedLocations)
        reload()
        if rejection == nil { readSkillsAgain(in: sources) }
    }

    func remove(_ url: URL, rereading sources: AIToolsSourcesStore?) {
        AIToolsProjectFolders.remove(url, from: defaults)
        rejection = nil
        reload()
        readSkillsAgain(in: sources)
    }

    private func reload() {
        folders = AIToolsProjectFolders.folders(from: defaults)
    }

    /// A read that still runs has the old list, so it counts as read. `checkAgain` keeps the off switch.
    private func readSkillsAgain(in sources: AIToolsSourcesStore?) {
        guard let sources, sources.readings[.skills] != nil || sources.runningReads[.skills] != nil else { return }
        sources.checkAgain(.skills)
    }
}

/// The Settings card under `AIToolsSettingsCard`: the project folders whose skills Wega lists.
struct AIToolsProjectFoldersCard: View {
    @Environment(AIToolsSourcesStore.self) private var sources: AIToolsSourcesStore?
    @State private var model = AIToolsProjectFoldersModel()

    static func isShown(for sources: AIToolsSourcesStore?) -> Bool {
        guard let sources else { return false }
        return sources.isSwitchOn && sources.sources.contains(.skills)
    }

    var body: some View {
        if Self.isShown(for: sources) {
            WegaCard {
                VStack(alignment: .leading, spacing: 0) {
                    WegaCardHeader(
                        icon: "folder.badge.gearshape", title: tr("Skille z projektów"),
                        caption: tr("Czytam tylko katalogi, które tu dodasz: skille w .agents, .claude, .gemini i .cursor oraz plik skills-lock.json. Projektów w podkatalogach nie szukam i niczego w projekcie nie zmieniam. Lokalizacje chronione (Dokumenty, Biurko, Pobrane, iCloud) odrzucam.")
                    )

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Spacer()
                            Button {
                                if let url = chooseDirectory() { model.add(url, rereading: sources) }
                            } label: { Label(tr("Dodaj katalog…"), systemImage: "plus") }
                                .controlSize(.small)
                        }

                        if let rejection = model.rejection {
                            Text(message(for: rejection))
                                .font(.wega(.subheadline))
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        ForEach(Array(model.folders.enumerated()), id: \.element) { index, url in
                            if index > 0 { Divider() }
                            row(url)
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    private func message(for rejection: CleanupProjectRootRejection) -> String {
        switch rejection {
        case .protectedLocation: tr("Ten katalog leży w lokalizacji chronionej, więc go nie przeczytam.")
        case .alreadyListed: tr("Ten katalog jest już na liście.")
        }
    }

    private func row(_ url: URL) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(.secondary).frame(width: 16)
            Text((url.path as NSString).abbreviatingWithTildeInPath)
                .font(.wega(.subheadline, monospaced: true))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button { model.remove(url, rereading: sources) } label: {
                Image(systemName: "trash").font(.wega(.subheadline))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(tr("Usuń"))
        }
    }

    private func chooseDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = tr("Dodaj katalog…")
        return panel.runModal() == .OK ? panel.url : nil
    }
}
