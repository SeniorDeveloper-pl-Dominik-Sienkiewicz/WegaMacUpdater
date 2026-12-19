import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@MainActor
@Suite("Decisions after the update check")
struct UpdateRunDecisionTests {
    private func package(_ name: String, kind: OutdatedItem.Kind = .formula) -> OutdatedItem {
        .init(key: UpdatePlanner.key(name: name, kind: kind), name: name, from: "1", to: "2", kind: kind)
    }

    private func report(_ pairs: [(OutdatedItem, ItemUpdateVerdict?)], stopped: Bool = false,
                        confirmed: Bool = true) -> UpdateRunReport {
        let outcomes = pairs.compactMap { item, verdict in
            verdict.map { ItemUpdateOutcome(key: item.key, name: item.name, kind: item.kind, verdict: $0) }
        }
        return .make(planned: pairs.map(\.0), summary: .init(items: outcomes, diagnostics: [], needsSudoPassword: false),
                     skippedKeys: stopped ? Set(pairs.filter { $0.1 == nil }.map { $0.0.key }) : [],
                     wasStopped: stopped, finishedAt: Date(), stillOutdatedKeys: [], confirmed: confirmed)
    }

    @Test func aConfirmedPublisherChangeIsNotACleanSuccess() {
        let changed = package("demo", kind: .cask)
        let report = report([(changed, .publisherChanged(old: "FIRST", new: "SECOND")), (package("git"), .succeeded)])
        #expect(report.status == .incomplete)
        #expect(report.updatedCount == 1)
        #expect(report.entries(in: .needsAttention).first?.offersPublisherTrust == true)
        #expect(report.entries(in: .updated).map(\.name) == ["git"])
        #expect(report.count(.failed) == 0)
    }

    @Test func stoppedAndUnconfirmedItemsNeverCountAsFailuresOrSuccesses() {
        let first = package("demo", kind: .cask)
        let check = report([(first, .notVerified), (package("git"), nil), (package("node", kind: .npm), .rolledBack)],
                           stopped: true, confirmed: false)
        #expect(check.status == .stopped)
        #expect(check.count(.failed) == 0 && check.updatedCount == 0)
        #expect(check.count(.notConfirmed) == 1 && check.count(.notStarted) == 1 && check.count(.rolledBack) == 1)
        #expect(UpdateRunResult.allCases.map(check.count).reduce(0, +) == check.plannedCount)
    }

    @Test func retryUsesOnlyCurrentSelectedFailuresAndRechecksBeforeExecution() throws {
        let scan = ScanStore()
        scan.status = .results
        scan.selected = ["f:other"]
        let items = ["git", "node", "tool", "other", "held"].map {
            BrewOutdatedItem(name: $0, installedVersions: ["1"], currentVersion: "3")
        }
        scan.brewOutdated = .init(formulae: items, casks: [])
        let run = report([(package("git"), .succeeded), (package("node"), .executionFailed),
                          (package("tool"), nil), (package("held"), .notVerified)], stopped: true)
        scan.setRunReport(run)
        scan.showsRunSummary = true
        scan.setRunReport(run)
        #expect(scan.showsRunSummary)
        #expect(Set(scan.retryCandidates(for: .all).map(\.key)) == ["f:node", "f:tool"])
        #expect(scan.makeRetryReview(["f:git", "f:tool"], for: .all) == nil)
        let plan = try #require(scan.makeRetryReview(["f:node", "f:tool"], for: .all))
        let retry = try #require(scan.removing("f:tool", from: plan, filter: .all))
        #expect(retry.keys == ["f:node"] && retry.targets.first?.to == "3")
        #expect(scan.selected == ["f:other"])
        #expect(scan.reserveReview(retry, filter: .all))
        #expect(!scan.reserveReview(retry, filter: .all))
        #expect(scan.canExecuteReview(retry))
        scan.closeRunReport()
        #expect(!scan.showsRunSummary)
        #expect(!scan.canExecuteReview(retry))
    }

    @Test func retryCannotIncludePublisherChangesOrRestoredApps() {
        let scan = ScanStore()
        scan.status = .results
        scan.brewOutdated = .init(formulae: [], casks: ["browser", "demo"].map {
            BrewOutdatedItem(name: $0, installedVersions: ["1"], currentVersion: "2")
        })
        scan.setRunReport(report([(package("browser", kind: .cask), .rolledBack),
                                  (package("demo", kind: .cask), .publisherChanged(old: "A", new: "B"))]))
        #expect(scan.retryCandidates(for: .all).isEmpty)
    }

    @Test func aRestoredAppCannotOfferTrustForTheReplacedSignature() throws {
        let browser = package("browser", kind: .cask)
        var run = report([(browser, .publisherChanged(old: "FIRST", new: "SECOND"))])
        #expect(run.publisherReviewOnly)
        run.markUndone(token: browser.name, restoredVersion: "1")
        let entry = try #require(run.entries.first)
        #expect(entry.result == .rolledBack)
        #expect(!entry.offersPublisherTrust)
        #expect(entry.note(undo: nil) == trf("cofnięto do %@", "1"))
        #expect(run.unsettledPublisherChanges.isEmpty)
    }

    @Test func undoRemovesTheItemFromTheSuccessGroup() {
        let browser = package("browser", kind: .cask)
        var run = report([(browser, .succeeded)])
        #expect(run.updatedCount == 1)
        run.markUndone(token: browser.name, restoredVersion: "1")
        #expect(run.entries(in: .updated).isEmpty)
        #expect(run.count(.rolledBack) == 1)
    }
}
