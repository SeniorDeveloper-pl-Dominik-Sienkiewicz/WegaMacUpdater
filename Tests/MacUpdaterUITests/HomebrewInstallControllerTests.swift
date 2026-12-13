import Foundation
import MacUpdaterCore
import Synchronization
import Testing
@testable import WegaMacUpdater

@Suite("Homebrew install controller")
@MainActor
struct HomebrewInstallControllerTests {

    private nonisolated static let sampleAsset = HomebrewInstallerAsset(
        version: "4.6.0",
        name: "Homebrew-4.6.0.pkg",
        downloadURL: URL(string: "https://github.com/Homebrew/brew/releases/download/4.6.0/Homebrew-4.6.0.pkg")!,
        releaseURL: URL(string: "https://github.com/Homebrew/brew/releases/tag/4.6.0")!
    )

    private final class ProbeState: Sendable {
        let brewInstalled = Mutex(false)
        let cltInstalled = Mutex(false)
        let openedURLs = Mutex<[URL]>([])
        let discardedURLs = Mutex<[URL]>([])
        let onInstalledCount = Mutex(0)
    }

    @Test("initial state reflects whether Command Line Tools are installed")
    func initialStateReflectsCLT() {
        let missing = HomebrewInstallController(
            dependencies: makeDeps(cltInstalled: false),
            onInstalled: {}
        )
        #expect(missing.state == .idle(cltInstalled: false))

        let present = HomebrewInstallController(
            dependencies: makeDeps(cltInstalled: true),
            onInstalled: {}
        )
        #expect(present.state == .idle(cltInstalled: true))
    }

    @Test("installCommandLineTools polls until CLT appears and transitions to idle(cltInstalled: true)")
    func installCommandLineToolsTransitionsWhenDetected() async {
        let probe = ProbeState()
        let controller = HomebrewInstallController(
            dependencies: makeDeps(probe: probe),
            onInstalled: {}
        )

        controller.installCommandLineTools()
        #expect(controller.state == .installingCLT)

        probe.cltInstalled.withLock { $0 = true }
        await waitUntil { controller.state == .idle(cltInstalled: true) }
        #expect(controller.state == .idle(cltInstalled: true))
    }

    @Test("installHomebrew fetches, downloads, verifies, opens installer, and notifies when brew appears")
    func installHomebrewHappyPath() async {
        let probe = ProbeState()
        probe.cltInstalled.withLock { $0 = true }
        let stagedURL = URL(fileURLWithPath: "/tmp/wega-test/Homebrew-4.6.0.pkg")

        var deps = makeDeps(probe: probe)
        deps.fetchLatestAsset = { Self.sampleAsset }
        deps.download = { _ in stagedURL }
        deps.verifyPackage = { _ in }
        deps.openInstaller = { url in
            probe.openedURLs.withLock { $0.append(url) }
            return true
        }

        let controller = HomebrewInstallController(
            dependencies: deps,
            onInstalled: { probe.onInstalledCount.withLock { $0 += 1 } }
        )

        await controller.installHomebrew()
        #expect(controller.state == .waitingForInstaller(version: "4.6.0"))
        #expect(probe.openedURLs.withLock { $0 } == [stagedURL])

        probe.brewInstalled.withLock { $0 = true }
        await waitUntil { controller.state == .installed }
        #expect(controller.state == .installed)
        #expect(probe.onInstalledCount.withLock { $0 } == 1)
        #expect(probe.discardedURLs.withLock { $0 } == [stagedURL])
    }

    @Test("installHomebrew discards download and never opens installer when signature verification fails")
    func installHomebrewRejectsInvalidSignature() async {
        let probe = ProbeState()
        probe.cltInstalled.withLock { $0 = true }
        let stagedURL = URL(fileURLWithPath: "/tmp/wega-test/Homebrew-4.6.0.pkg")

        var deps = makeDeps(probe: probe)
        deps.fetchLatestAsset = { Self.sampleAsset }
        deps.download = { _ in stagedURL }
        deps.verifyPackage = { _ in throw CodeSignatureVerifier.VerifyError.teamIDMismatch(found: "BAD", expected: "927JGANW46") }
        deps.openInstaller = { url in
            probe.openedURLs.withLock { $0.append(url) }
            return true
        }

        let controller = HomebrewInstallController(dependencies: deps, onInstalled: {})
        await controller.installHomebrew()

        #expect(probe.openedURLs.withLock { $0 }.isEmpty)
        #expect(probe.discardedURLs.withLock { $0 } == [stagedURL])
        if case .failed = controller.state {
            // Expected
        } else {
            Issue.record("Expected failed state, got \(controller.state)")
        }
    }

    @Test("installHomebrew transitions to failed when release metadata or download fails")
    func installHomebrewHandlesFetchAndDownloadFailure() async {
        let probe = ProbeState()
        probe.cltInstalled.withLock { $0 = true }

        var noAssetDeps = makeDeps(probe: probe)
        noAssetDeps.fetchLatestAsset = { nil }
        let noAssetController = HomebrewInstallController(dependencies: noAssetDeps, onInstalled: {})
        await noAssetController.installHomebrew()
        #expect(probe.openedURLs.withLock { $0 }.isEmpty)
        if case .failed = noAssetController.state { } else {
            Issue.record("Expected failed state when release is nil")
        }

        var downloadFailDeps = makeDeps(probe: probe)
        downloadFailDeps.fetchLatestAsset = { Self.sampleAsset }
        downloadFailDeps.download = { _ in throw URLError(.notConnectedToInternet) }
        let downloadFailController = HomebrewInstallController(dependencies: downloadFailDeps, onInstalled: {})
        await downloadFailController.installHomebrew()
        #expect(probe.openedURLs.withLock { $0 }.isEmpty)
        if case .failed = downloadFailController.state { } else {
            Issue.record("Expected failed state when download throws")
        }
    }

    private func makeDeps(cltInstalled: Bool) -> HomebrewInstallController.Dependencies {
        let probe = ProbeState()
        probe.cltInstalled.withLock { $0 = cltInstalled }
        return makeDeps(probe: probe)
    }

    private func makeDeps(probe: ProbeState) -> HomebrewInstallController.Dependencies {
        HomebrewInstallController.Dependencies(
            isBrewInstalled: { probe.brewInstalled.withLock { $0 } },
            isCLTInstalled: { probe.cltInstalled.withLock { $0 } },
            launchCLTInstaller: {},
            fetchLatestAsset: { Self.sampleAsset },
            download: { _ in URL(fileURLWithPath: "/tmp/wega-test/Homebrew-4.6.0.pkg") },
            discardDownload: { url in probe.discardedURLs.withLock { $0.append(url) } },
            verifyPackage: { _ in },
            openInstaller: { url in
                probe.openedURLs.withLock { $0.append(url) }
                return true
            },
            isAppleSilicon: { true },
            pollInterval: .milliseconds(5)
        )
    }

    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}
