import Foundation
import Testing
import MacUpdaterCore
@testable import WegaMacUpdater

/// The private download folder goes away on every exit with no further reader, and stays where
/// Installer.app, an uncertain installation or a cancelled helper call may still read the package.
@Suite("Self-update download cleanup")
@MainActor
struct SelfUpdateDownloadCleanupTests {
    private struct Refused: Error {}

    private let asset = ReleaseAsset(name: "Wega.pkg", url: URL(fileURLWithPath: "/tmp/Wega.pkg"))

    @Test func aRejectedSignatureRemovesTheDownloadFolder() async throws {
        let scratch = try DownloadScratch()
        defer { scratch.remove() }
        let controller = controller(scratch, verify: { _, _ in throw Refused() })

        await controller.apply(.install(pkg: asset), version: "3.0") { _ in }

        #expect(!scratch.folderExists)
    }

    @Test func aHelperInstallRemovesTheDownloadFolder() async throws {
        let scratch = try DownloadScratch()
        defer { scratch.remove() }
        let controller = controller(scratch, installTracked: { _, _ in true })

        await controller.apply(.install(pkg: asset), version: "3.0") { _ in }

        #expect(!scratch.folderExists)
        #expect(controller.state == .installedPendingRestart(version: "3.0"))
    }

    @Test func aPackageHandedToInstallerKeepsItsFolder() async throws {
        let opened = try DownloadScratch()
        defer { opened.remove() }
        let downloadAndOpen = controller(opened)

        await downloadAndOpen.apply(.downloadAndOpen(asset: asset), version: "3.0") { _ in }

        #expect(opened.folderExists)

        let fallback = try DownloadScratch()
        defer { fallback.remove() }
        let helperFailure = controller(fallback, installTracked: { _, _ in throw Refused() })

        await helperFailure.apply(.install(pkg: asset), version: "3.0") { _ in }

        #expect(fallback.folderExists)
    }

    @Test func aFallbackThatOpenedNothingRemovesTheDownloadFolder() async throws {
        let scratch = try DownloadScratch()
        defer { scratch.remove() }
        let controller = controller(
            scratch,
            installOrOpen: { _, _ in throw Refused() },
            installTracked: { _, _ in throw Refused() }
        )

        await controller.apply(.install(pkg: asset), version: "3.0") { _ in }

        #expect(!scratch.folderExists)
    }

    @Test func anUncertainOrCancelledInstallationKeepsTheFolder() async throws {
        let uncertain = try DownloadScratch()
        defer { uncertain.remove() }
        let pending = controller(uncertain, installTracked: { _, _ in throw Refused() }, pendingAfterFailure: true)

        await pending.apply(.install(pkg: asset), version: "3.0") { _ in }

        #expect(pending.state == .installationUncertain)
        #expect(uncertain.folderExists)

        let cancelled = try DownloadScratch()
        defer { cancelled.remove() }
        let cancelledController = controller(cancelled, installTracked: { _, _ in throw CancellationError() })

        await cancelledController.apply(.install(pkg: asset), version: "3.0") { _ in }

        #expect(cancelled.folderExists)
    }

    private func controller(
        _ scratch: DownloadScratch,
        verify: @escaping @Sendable (URL, String?) throws -> Void = { _, _ in },
        installOrOpen: @escaping @MainActor @Sendable (SelfUpdateAction, URL) async throws -> Bool = { _, _ in false },
        installTracked: (@MainActor @Sendable (URL, String) async throws -> Bool)? = nil,
        pendingAfterFailure: Bool = false
    ) -> SelfUpdateController {
        let pending = PendingFlag()
        let tracked = installTracked.map { install in
            { @MainActor @Sendable (url: URL, version: String) async throws -> Bool in
                pending.value = pendingAfterFailure
                return try await install(url, version)
            }
        }
        return SelfUpdateController(dependencies: .init(
            check: { .upToDate },
            download: { _ in scratch.package },
            verify: verify,
            installOrOpen: installOrOpen,
            openFallback: {}, relaunch: {}, isBusy: { false },
            fetchHistory: { _ in .unavailable },
            installTracked: tracked,
            hasPendingInstallation: { pending.value }
        ), upgrades: UpgradeCoordinator(operations: OperationCoordinator()))
    }
}

@MainActor
private final class PendingFlag {
    var value = false
}

/// A package placed by the production code under the real temporary directory.
private struct DownloadScratch {
    let package: URL

    var folder: URL { package.deletingLastPathComponent() }
    var folderExists: Bool { FileManager.default.fileExists(atPath: folder.path) }

    init() throws {
        let staged = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleanup-test-\(UUID().uuidString).pkg")
        try Data("pkg".utf8).write(to: staged)
        package = try SelfUpdateDownloadFolder.place(
            staged, named: "Wega.pkg", under: FileManager.default.temporaryDirectory
        )
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}
