import AppKit
import Foundation
import MacUpdaterCore
import WegaHelperKit

/// Owns the graphical Homebrew installation flow: Apple Command Line Tools prerequisite,
/// downloading and signature-pinning Homebrew's official `.pkg`, launching `Installer.app`,
/// and polling until `brew` appears on disk.
@MainActor
final class HomebrewInstallController: ObservableObject {
    enum State: Equatable {
        case idle(cltInstalled: Bool)
        case installingCLT
        case fetchingRelease
        case downloading(version: String)
        case verifying(version: String)
        case waitingForInstaller(version: String)
        case installed
        case failed(String)
    }

    struct Dependencies: Sendable {
        var isBrewInstalled: @Sendable () -> Bool
        var isCLTInstalled: @Sendable () -> Bool
        var launchCLTInstaller: @Sendable () throws -> Void
        var fetchLatestAsset: @Sendable () async -> HomebrewInstallerAsset?
        var download: @Sendable (URL) async throws -> URL
        var discardDownload: @Sendable (URL) -> Void
        var verifyPackage: @Sendable (URL) throws -> Void
        var openInstaller: @MainActor @Sendable (URL) -> Bool
        var isAppleSilicon: @Sendable () -> Bool
        var pollInterval: Duration

        static let live = Dependencies(
            isBrewInstalled: { BinaryLocator().locateBrew() != nil },
            isCLTInstalled: { CommandLineToolsChecker.status() == .installed },
            launchCLTInstaller: { try CommandLineToolsChecker.launchInstaller() },
            fetchLatestAsset: { await HomebrewInstallerRelease.fetchLatest() },
            download: { source in
                let (temporary, _) = try await URLSession.shared.download(from: source)
                return try SelfUpdateDownloadFolder.place(
                    temporary,
                    named: source.lastPathComponent,
                    under: FileManager.default.temporaryDirectory
                )
            },
            discardDownload: { url in
                SelfUpdateDownloadFolder.discard(
                    url,
                    under: FileManager.default.temporaryDirectory,
                    removingBareFile: true
                )
            },
            verifyPackage: { url in
                try CodeSignatureVerifier.verifyPackageSignature(
                    at: url,
                    allowedTeamIDs: HomebrewInstallerRelease.allowedTeamIDs
                )
            },
            openInstaller: { url in
                NSWorkspace.shared.open(url)
            },
            isAppleSilicon: {
                #if arch(arm64)
                true
                #else
                false
                #endif
            },
            pollInterval: .seconds(2)
        )
    }

    @Published private(set) var state: State

    var supportsGraphicalInstaller: Bool { dependencies.isAppleSilicon() }

    private let dependencies: Dependencies
    private let onInstalled: @MainActor () -> Void
    private var pollingTask: Task<Void, Never>?
    private var stagedPackageURL: URL?

    init(
        dependencies: Dependencies = .live,
        onInstalled: @escaping @MainActor () -> Void
    ) {
        self.dependencies = dependencies
        self.onInstalled = onInstalled
        if dependencies.isBrewInstalled() {
            self.state = .installed
        } else {
            self.state = .idle(cltInstalled: dependencies.isCLTInstalled())
        }
    }

    func cancelPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    func refreshStatus() {
        if dependencies.isBrewInstalled() {
            completeInstallation()
            return
        }

        switch state {
        case .idle, .failed:
            state = .idle(cltInstalled: dependencies.isCLTInstalled())
        case .installingCLT:
            if dependencies.isCLTInstalled() {
                cancelPolling()
                state = .idle(cltInstalled: true)
            }
        case .fetchingRelease, .downloading, .verifying, .waitingForInstaller, .installed:
            break
        }
    }

    func installCommandLineTools() {
        guard case .idle(cltInstalled: false) = state else { return }
        do {
            try dependencies.launchCLTInstaller()
            state = .installingCLT
            startCLTPolling()
        } catch {
            WegaLog.error(.app, "Instalacja Command Line Tools nie powiodła się: \(error.localizedDescription)")
            state = .failed(tr("Nie udało się uruchomić instalatora narzędzi wiersza poleceń Apple."))
        }
    }

    func installHomebrew() async {
        switch state {
        case .idle, .failed:
            break
        case .installingCLT, .fetchingRelease, .downloading, .verifying, .waitingForInstaller, .installed:
            return
        }

        if dependencies.isBrewInstalled() {
            completeInstallation()
            return
        }

        cleanupStagedPackage()
        state = .fetchingRelease
        guard let asset = await dependencies.fetchLatestAsset() else {
            WegaLog.warning(.app, "Nie udało się pobrać informacji o wydaniu Homebrew .pkg.")
            state = .failed(tr("Nie udało się pobrać najnowszego instalatora Homebrew z GitHuba."))
            return
        }

        state = .downloading(version: asset.version)
        let downloadedURL: URL
        do {
            downloadedURL = try await dependencies.download(asset.downloadURL)
        } catch {
            WegaLog.error(.app, "Pobieranie Homebrew .pkg nie powiodło się: \(error.localizedDescription)")
            state = .failed(tr("Nie udało się pobrać instalatora Homebrew."))
            return
        }

        state = .verifying(version: asset.version)
        do {
            try dependencies.verifyPackage(downloadedURL)
        } catch {
            dependencies.discardDownload(downloadedURL)
            WegaLog.warning(.app, "Odrzucono podpis pakietu Homebrew: \(error.localizedDescription)")
            state = .failed(tr("Pobrany pakiet Homebrew nie przeszedł weryfikacji podpisu Apple."))
            return
        }

        stagedPackageURL = downloadedURL
        guard dependencies.openInstaller(downloadedURL) else {
            cleanupStagedPackage()
            WegaLog.error(.app, "Nie udało się otworzyć systemowego Instalatora dla pakietu Homebrew.")
            state = .failed(tr("Nie udało się otworzyć systemowego Instalatora macOS."))
            return
        }

        WegaLog.info(.app, "Otwarto instalator Homebrew \(asset.version) w systemowym Instalatorze.")
        state = .waitingForInstaller(version: asset.version)
        startBrewPolling()
    }

    private func startCLTPolling() {
        cancelPolling()
        let interval = dependencies.pollInterval
        pollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                if self.dependencies.isBrewInstalled() {
                    self.completeInstallation()
                    return
                }
                if self.dependencies.isCLTInstalled() {
                    self.pollingTask = nil
                    self.state = .idle(cltInstalled: true)
                    return
                }
            }
        }
    }

    private func startBrewPolling() {
        cancelPolling()
        let interval = dependencies.pollInterval
        pollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                if self.dependencies.isBrewInstalled() {
                    self.completeInstallation()
                    return
                }
            }
        }
    }

    private func completeInstallation() {
        cancelPolling()
        cleanupStagedPackage()
        if state != .installed {
            state = .installed
            onInstalled()
        }
    }

    private func cleanupStagedPackage() {
        if let url = stagedPackageURL {
            stagedPackageURL = nil
            dependencies.discardDownload(url)
        }
    }
}
