import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Odinstaluj review sheet") @MainActor
struct UninstallReviewSheetPinTests {
    private static let sheetFiles = ["UninstallDialog", "UninstallLeftoverSelection", "UninstallResultList"]

    private static func source(_ name: String) throws -> String {
        try PackageSourceLocator.read("Sources/MacUpdater/\(name).swift")
    }

    private static func app(_ name: String, brew: Bool = false) -> ApplicationInfo {
        ApplicationInfo(path: URL(fileURLWithPath: "/Applications/\(name).app"), name: name,
                        bundleIdentifier: "test.\(name)", version: "1", installDate: nil, updateDate: nil,
                        isManagedByBrew: brew, caskToken: brew ? name.lowercased() : nil)
    }

    @Test func theDialogSitsInTheSharedDestructiveSheetWithARemoveControlPerApp() throws {
        let dialog = try Self.source("UninstallDialog")
        #expect(dialog.contains("WegaConfirmationSheet("))
        #expect(dialog.contains("isConfirmEnabled: !isRefreshing && !targets.isEmpty"),
                "confirming waits for a refresh and is impossible once every app is taken out")
        #expect(dialog.contains("onRemove(app.id)"))
        #expect(dialog.contains("trf(\"Usuń z wyboru: %@\", app.name)"))
        #expect(!dialog.contains(".frame(width: 480)"), "the shared sheet sets the width")

        let trashOnly = UninstallDialog(targets: [Self.app("Manual")], routes: [Self.app("Manual").id: .userTrash],
                                        onCancel: {}, onConfirm: { _ in })
        #expect(trashOnly.confirmRole == .destructive)
        let allBlocked = UninstallDialog(targets: [Self.app("Locked")], routes: [Self.app("Locked").id: .blocked(.unverifiedCopy)],
                                         onCancel: {}, onConfirm: { _ in })
        #expect(allBlocked.confirmRole == .standard, "a confirm that removes nothing is not dressed as destructive")
    }

    @Test func theConfirmButtonIsTheSheetsOnlyDangerButton() throws {
        for name in Self.sheetFiles {
            let file = try Self.source(name)
            #expect(!file.contains(".tint(Color.wegaDanger)"), "\(name)")
            #expect(!file.contains(".borderedProminent"), "\(name)")
        }
        let shared = try Self.source("WegaConfirmationSheet")
        let destructive = try #require(shared.range(of: "case .destructive:"))
        let standard = try #require(shared.range(of: "case .standard:"))
        #expect(shared[destructive.upperBound..<standard.lowerBound].contains(".tint(Color.wegaDanger)"))
        #expect(!shared[destructive.upperBound..<standard.lowerBound].contains(".keyboardShortcut(.defaultAction)"),
                "Return never confirms an uninstall")
    }

    @Test func noWegaAndNoAdHocSurfacesInTheSheetOrTheResult() throws {
        for name in Self.sheetFiles {
            let file = try Self.source(name)
            #expect(!file.contains("WegaHead("), "\(name)")
            #expect(!file.contains("WegaFull("), "\(name)")
            #expect(!file.contains("controlBackgroundColor"), "\(name)")
            #expect(!file.contains(".shadow("), "\(name)")
        }
    }

    @Test func replayingRemovalsKeepsTheUsersTicksAndNamesEveryAppTakenOut() {
        let alpha = Self.app("Alpha"), beta = Self.app("Beta"), gamma = Self.app("Gamma")
        let shared = LeftoverItem(url: URL(fileURLWithPath: "/Users/u/Library/Shared"), source: .bundleIdentifier,
                                  coTargets: [alpha.id, beta.id])
        let gammaOwn = LeftoverItem(url: URL(fileURLWithPath: "/Users/u/Library/GammaOwn"), source: .bundleIdentifier)
        let opened = UninstallReviewList(
            installed: [alpha, beta, gamma], selected: [alpha.id, beta.id, gamma.id], protections: [:],
            routes: [alpha.id: .userTrash, beta.id: .userTrash, gamma.id: .userTrash], runningStates: [:],
            copies: UninstallCopyPlan(),
            leftoverGroups: [LeftoverGroup(app: alpha, items: [shared]), LeftoverGroup(app: beta, items: [shared]),
                             LeftoverGroup(app: gamma, items: [shared, gammaOwn])],
            selectedLeftovers: []
        )

        let review = opened.replaying([alpha.id, beta.id], ticked: [shared.id, gammaOwn.id])

        #expect(review.targets.map(\.name) == ["Gamma"])
        #expect(review.leftoverGroups.map(\.app.name) == ["Gamma"])
        #expect(review.selectedLeftovers == [shared.id, gammaOwn.id], "ticks the user set after the sheet opened survive")
        #expect(withLanguage(.pl) { review.keptNote(for: shared) } == "zostaje — używa jej też Alpha, Beta")
        #expect(opened.replaying([gamma.id], ticked: [gammaOwn.id]).selectedLeftovers.isEmpty,
                "a removed app's own ticked file is no longer trashed")
    }
}
