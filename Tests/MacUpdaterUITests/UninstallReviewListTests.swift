import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Odinstaluj review list")
struct UninstallReviewListTests {
    private static func app(_ name: String, bundle: String? = nil, path: String? = nil) -> ApplicationInfo {
        ApplicationInfo(path: URL(fileURLWithPath: path ?? "/Applications/\(name).app"), name: name,
                        bundleIdentifier: bundle ?? "test.\(name)", version: "1", installDate: nil, updateDate: nil,
                        isManagedByBrew: false)
    }

    private static func item(_ path: String, coTargets: [String] = []) -> LeftoverItem {
        LeftoverItem(url: URL(fileURLWithPath: path), source: .bundleIdentifier, coTargets: coTargets)
    }

    private static let alpha = app("Alpha"), beta = app("Beta"), gamma = app("Gamma")

    private static func list(
        installed: [ApplicationInfo] = [alpha, beta, gamma], selected: Set<String>? = nil,
        protections: [String: UninstallProtection] = [:], groups: [LeftoverGroup] = [], ticked: Set<String> = [],
        copies: UninstallCopyPlan = UninstallCopyPlan()
    ) -> UninstallReviewList {
        let chosen = selected ?? Set(installed.map(\.id))
        let targets = UninstallSelection.targets(filtered: installed, selected: chosen, protections: protections)
        return UninstallReviewList(
            installed: installed, selected: chosen, protections: protections,
            routes: Dictionary(uniqueKeysWithValues: targets.map { ($0.id, UninstallRouteDecision.userTrash) }),
            runningStates: Dictionary(uniqueKeysWithValues: targets.map { ($0.id, RunningApplicationResolution.notRunning) }),
            copies: copies, leftoverGroups: groups, selectedLeftovers: ticked
        )
    }

    @Test func removingAnAppDropsItEverywhereInTheFrozenState() {
        let alphaFile = Self.item("/Users/u/Library/Alpha"), betaFile = Self.item("/Users/u/Library/Beta")
        var review = Self.list(
            groups: [LeftoverGroup(app: Self.alpha, items: [alphaFile]), LeftoverGroup(app: Self.beta, items: [betaFile])],
            ticked: [alphaFile.id, betaFile.id]
        )
        review.remove(Self.alpha.id)
        #expect(review.targets.map(\.name) == ["Beta", "Gamma"])
        #expect(review.selected == [Self.beta.id, Self.gamma.id])
        #expect(review.routes.keys.sorted() == [Self.beta.id, Self.gamma.id].sorted())
        #expect(review.runningStates.keys.sorted() == [Self.beta.id, Self.gamma.id].sorted())
        #expect(review.leftoverGroups.map(\.app.name) == ["Beta"])
        #expect(review.selectedLeftovers == [betaFile.id])
    }

    @Test func removingOneOfTwoSelectedCopiesLiftsTheCopyConflict() {
        let first = Self.app("Fixture", bundle: "test.fixture", path: "/Applications/Fixture.app")
        let second = Self.app("Fixture", bundle: "test.fixture", path: "/Users/u/Applications/Fixture.app")
        let copies = UninstallCopyPlan().selecting([first, second])
        var review = Self.list(installed: [first, second], copies: copies)
        #expect(review.copies.block(for: first) == .multipleSelectedCopies)
        review.remove(second.id)
        #expect(review.copies.block(for: first) == nil)
    }

    @Test func aLeftoverSharedWithARemovedAppStaysAndSaysWhichApp() {
        let shared = Self.item("/Users/u/Library/Shared", coTargets: [Self.alpha.id])
        let own = Self.item("/Users/u/Library/BetaOnly")
        var review = Self.list(
            selected: [Self.alpha.id, Self.beta.id],
            groups: [LeftoverGroup(app: Self.alpha, items: [shared]), LeftoverGroup(app: Self.beta, items: [shared, own])],
            ticked: [shared.id, own.id]
        )
        #expect(review.keptNote(for: shared) == nil)
        review.remove(Self.alpha.id)
        #expect(review.leftoverGroups.map(\.app.name) == ["Beta"])
        #expect(review.leftoverGroups.first?.items.map(\.id) == [shared.id, own.id])
        #expect(review.selectedLeftovers == [shared.id, own.id])
        #expect(withLanguage(.pl) { review.keptNote(for: shared) } == "zostaje — używa jej też Alpha")
        #expect(withLanguage(.en) { review.keptNote(for: shared) } == "stays — Alpha uses it too")
        #expect(review.keptNote(for: own) == nil)
    }

    @Test func emptyingTheListDisablesConfirmation() {
        var review = Self.list(selected: [Self.alpha.id])
        #expect(review.canConfirm)
        review.remove(Self.alpha.id)
        #expect(review.targets.isEmpty)
        #expect(!review.canConfirm)
        #expect(!Self.list(selected: []).canConfirm)
    }

    @Test func appsHiddenBySearchOrByThePillAreStillListed() {
        let hidden = Self.app("Hidden"), shown = Self.app("Shown")
        let review = Self.list(installed: [hidden, shown])
        #expect(review.targets.map(\.name) == ["Hidden", "Shown"])
    }

    @Test func protectedAppsNeverAppear() {
        let review = Self.list(protections: [Self.beta.id: .systemApplication])
        #expect(review.targets.map(\.name) == ["Alpha", "Gamma"])
        #expect(!review.selected.contains(Self.beta.id))
    }
}
