import Testing
import Foundation
@testable import MacUpdaterCore

/// UX-11g — the menu-bar dropdown used to report only *how many* updates were found, never
/// *which* apps. These tests pin the projection the dropdown lists from: the display names
/// of everything a background check found outdated, in the badge's order and under the same
/// ignore/pin rules — so the list can never disagree with the count next to it.
@Suite("MenuBarScanResult names")
struct MenuBarScanResultNamesTests {

    private func manual(_ name: String) -> ManualOutdatedApp {
        ManualOutdatedApp(name: name,
                          path: URL(fileURLWithPath: "/Applications/\(name).app"),
                          installedVersion: "1.0", availableVersion: "2.0", source: .sparkle)
    }

    /// A result shaped exactly the way `MenuBarUpdateChecker` builds one, with `total`
    /// computed the way the checker computes it (policy-filtered items + manual).
    private func checkerResult(policies: [String: UpdatePolicy] = [:]) -> MenuBarScanResult {
        let brew = BrewOutdated(
            formulae: [BrewOutdatedItem(name: "wget", installedVersions: ["1.0"], currentVersion: "1.1")],
            casks:    [BrewOutdatedItem(name: "figma", installedVersions: ["1.0"], currentVersion: "2.0")]
        )
        let mas = [MasOutdatedApp(appStoreID: "409183694", name: "Keynote",
                                  installedVersion: "13.0", currentVersion: "14.0")]
        let npm = [NpmGlobalOutdated(name: "typescript", installedVersion: "5.3", latestVersion: "5.4")]
        let manualApps = [manual("Zed")]

        let items = UpdatePlanner.applyPolicies(
            UpdatePlanner.outdatedItems(brew: brew, mas: mas, npm: npm), policies: policies
        )
        let visibleManual = UpdatePlanner.applyPolicies(manualApps, policies: policies)
        return MenuBarScanResult(
            brew: brew, mas: mas, npm: npm, manualApps: manualApps,
            failedChecks: 0, scannedAt: Date(), total: items.count + visibleManual.count
        )
    }

    /// The dropdown lists every source, in the badge's order: formulae, casks, App Store,
    /// npm, then the manually-checked apps.
    @Test func namesCoverEverySourceInBadgeOrder() {
        let names = checkerResult().outdatedDisplayNames()

        #expect(names == ["wget", "figma", "Keynote", "typescript", "Zed"])
    }

    /// The list must never disagree with the number beside it: one name per counted update.
    @Test func nameCountMatchesBadgeTotal() {
        let result = checkerResult()

        #expect(result.outdatedDisplayNames().count == result.total)
    }

    /// An ignored app is dropped from the list exactly as it is dropped from the count.
    @Test func ignoredAppsAreOmittedJustLikeTheBadge() {
        let policies = [UpdatePlanner.key(name: "figma", kind: .cask): UpdatePolicy.ignored]
        let result = checkerResult(policies: policies)

        let names = result.outdatedDisplayNames(policies: policies)
        #expect(!names.contains("figma"))
        #expect(names == ["wget", "Keynote", "typescript", "Zed"])
        #expect(names.count == result.total)
    }

    private func result(casks: [String], manual names: [String] = []) -> MenuBarScanResult {
        let brew = BrewOutdated(formulae: [], casks: casks.map {
            BrewOutdatedItem(name: $0, installedVersions: ["1.0"], currentVersion: "2.0")
        })
        return MenuBarScanResult(brew: brew, mas: [], npm: [], manualApps: names.map(manual),
                                 failedChecks: 0, scannedAt: Date(), total: casks.count + names.count)
    }

    /// M4 — the notification spells out the first two names, and those were simply the first
    /// two outdated apps: a round that added one app at the end announced two old ones.
    @Test func theAppsThatAreNewComeFirst() {
        let previous = result(casks: ["figma", "zoom", "slack"])
        let current = result(casks: ["figma", "zoom", "slack", "arc"])

        #expect(current.outdatedDisplayNames(newSince: previous) == ["arc", "figma", "zoom", "slack"])
    }

    /// Identity is the source-tagged key, not the name: a manual app is new when its path is.
    @Test func aManualAppIsNewByItsPath() {
        let previous = result(casks: ["figma", "zoom"], manual: ["Zed"])
        let current = result(casks: ["figma", "zoom"], manual: ["Zed", "Arc"])

        #expect(current.outdatedDisplayNames(newSince: previous) == ["Arc", "figma", "zoom", "Zed"])
    }

    /// Without an earlier round everything is new, and the badge order stands.
    @Test func withoutAnEarlierRoundTheOrderStands() {
        let current = result(casks: ["figma", "zoom", "arc"])

        #expect(current.outdatedDisplayNames(newSince: nil) == ["figma", "zoom", "arc"])
        #expect(current.outdatedDisplayNames(newSince: current) == ["figma", "zoom", "arc"])
    }

    /// Nothing outdated → nothing to name.
    @Test func nothingOutdatedYieldsNoNames() {
        let empty = MenuBarScanResult(brew: nil, mas: [], npm: [], manualApps: [],
                                      failedChecks: 0, scannedAt: Date(), total: 0)

        #expect(empty.outdatedDisplayNames().isEmpty)
    }
}
