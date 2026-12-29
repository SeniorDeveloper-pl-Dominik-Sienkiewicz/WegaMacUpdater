import Foundation
import Testing
import MacUpdaterCore
@testable import WegaMacUpdater

/// UXP-01 — a zero after a failed or partial check must never read as "up to date".
@Suite("Menu bar status") @MainActor
struct MenuBarStatusPresentationTests {
    @Test func liveWorkTakesPrecedenceOverThePreviousResult() {
        var status = MenuBarStatusPresentation(count: 4, isChecking: false, failed: false, incomplete: false, lastCheck: .now)
        #expect(status.showsResults)
        status.windowScanning = true
        #expect(!status.showsResults)
        status.windowScanning = false
        status.run = .init(completedUnits: 1, totalUnits: 3, isStopping: true)
        #expect(!status.showsResults)
        let background = MenuBarStatusPresentation(count: 4, isChecking: true, failed: false, incomplete: false, lastCheck: .now)
        #expect(!background.showsResults)
    }

    @Test func incompleteZeroCannotClaimEverythingIsCurrent() {
        let status = MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: true, lastCheck: .now)
        #expect(status.statusText == tr("skan niepełny"))
    }

    @Test func zeroAfterAFailedCheckIsNotUpToDate() {
        let p = MenuBarStatusPresentation(count: 0, isChecking: false, failed: true, incomplete: true, lastCheck: .now)
        #expect(p.accessibilityLabel == tr("Nie udało się sprawdzić"))
        #expect(p.statusText == tr("Nie udało się sprawdzić"))
    }

    @Test func updatesFromAnIncompleteCheckSayItIsIncomplete() {
        let p = MenuBarStatusPresentation(count: 3, isChecking: false, failed: false, incomplete: true, lastCheck: .now)
        #expect(p.statusText == trp("%@ aktualizacji dostępnych", 3) + " · " + tr("skan niepełny"))
        #expect(p.accessibilityLabel == p.statusText)
    }

    @Test func onlyACompleteZeroIsUpToDate() {
        #expect(MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false, lastCheck: .now)
            .accessibilityLabel == tr("Wszystko aktualne"))
        #expect(MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false, lastCheck: nil)
            .statusText == tr("Jeszcze nie sprawdzano"))
        #expect(MenuBarStatusPresentation(count: 0, isChecking: true, failed: false, incomplete: false, lastCheck: nil)
            .accessibilityLabel == tr("Sprawdzam aktualizacje…"))
    }

    /// With no app update, a newer plugin makes the headline say the apps are current; without one
    /// the headline keeps saying everything is current.
    @Test func aNewerPluginSaysTheAppsAreUpToDate() {
        let now = Date()
        withLanguage(.pl) {
            #expect(MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false, lastCheck: now, newerPlugins: 2)
                .statusText == "Aplikacje są aktualne")
            #expect(MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false, lastCheck: now, newerPlugins: 0)
                .statusText == "Wszystko aktualne")
        }
        withLanguage(.en) {
            #expect(MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false, lastCheck: now, newerPlugins: 2)
                .statusText == "Apps are up to date")
        }
    }

    /// Only the all-clear wording depends on plugins: every other status text is the same with
    /// and without a newer plugin.
    @Test func everyOtherStatusTextIsTheSameWithAndWithoutPlugins() {
        let now = Date()
        withLanguage(.pl) {
            let allCurrent = MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false, lastCheck: now)
            var wired = allCurrent
            wired.newerPlugins = 2
            #expect(wired.statusText != allCurrent.statusText, "the all-clear wording does change")
            let others: [MenuBarStatusPresentation] = [
                MenuBarStatusPresentation(count: 4, isChecking: false, failed: false, incomplete: false, lastCheck: now),
                MenuBarStatusPresentation(count: 3, isChecking: false, failed: false, incomplete: true, lastCheck: now, securityCount: 1),
                MenuBarStatusPresentation(count: 0, isChecking: false, failed: true, incomplete: true, lastCheck: now),
                MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: true, lastCheck: now),
                MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false, lastCheck: nil),
                MenuBarStatusPresentation(count: 0, isChecking: true, failed: false, incomplete: false, lastCheck: nil),
                MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false, lastCheck: now, windowScanning: true),
                MenuBarStatusPresentation(count: 0, isChecking: false, failed: false, incomplete: false, lastCheck: now,
                                          run: WindowRunStatus(completedUnits: 1, totalUnits: 3, isStopping: false)),
            ]
            for status in others {
                var withPlugins = status
                withPlugins.newerPlugins = 2
                #expect(withPlugins.statusText == status.statusText, "\(status.statusText)")
            }
        }
    }

    /// The number at the menu-bar icon is the number of app updates, with or without plugins.
    @Test func theIconNumberIsTheSameWithAndWithoutPlugins() {
        let now = Date()
        withLanguage(.pl) {
            let plain = MenuBarStatusPresentation(count: 3, isChecking: false, failed: false, incomplete: false, lastCheck: now)
            let withPlugins = MenuBarStatusPresentation(count: 3, isChecking: false, failed: false, incomplete: false, lastCheck: now, newerPlugins: 2)
            #expect(withPlugins.count == 3 && plain.count == 3)
            #expect(withPlugins.accessibilityLabel == plain.accessibilityLabel)
            #expect(withPlugins.showsResults == plain.showsResults)
        }
    }

    /// A cancelled scan lands on `.results` without `.finished`; it must earn no comment at all.
    @Test func aCancelledScanTriggersNoQuip() throws {
        let file = #filePath
        let root = URL(filePath: file).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "Sources/MacUpdater/DetailColumn.swift"), encoding: .utf8)
        #expect(text.contains("scan.progress == .finished"))
    }
}
