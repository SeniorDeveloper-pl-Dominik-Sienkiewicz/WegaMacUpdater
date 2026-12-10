import Foundation
@testable import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Porządki review sheet, in-use step and batch lines") @MainActor
struct CleanupBatchReviewTests {
    private static let home = URL(filePath: "/Users/review-test", directoryHint: .isDirectory)

    private static func finding(
        _ tool: String, _ relativePath: String, action: (URL) -> CleanupAction, risk: CleanupRisk = .low,
        status: CleanupStatus = .unused, detector: CleanupDetectorID = .gradle
    ) -> CleanupFinding {
        let url = home.appending(path: relativePath, directoryHint: .notDirectory)
        return CleanupFinding(
            detector: detector, tool: tool, path: url, realpath: url, source: nil, version: nil, size: 2_000_000,
            status: status, reason: .unusedGradleDistribution, action: action(url), risk: risk,
            bucket: .needsDecision, identity: nil
        )
    }

    private static func report(_ findings: [CleanupFinding]) -> CleanupReport {
        let path = CleanupPathSnapshot(entries: ["/usr/bin"], ignoredEntries: [], shell: nil, capturedAt: nil, isApproximate: true)
        return CleanupReport(createdAt: .now, path: path, findings: findings, notes: [], skippedProtected: [])
    }

    private static func installers(_ names: [String]) async throws -> (root: URL, files: [ReviewedCleanupFile]) {
        let root = URL(filePath: "/private/tmp", directoryHint: .isDirectory)
            .appending(component: "wega-batch-review-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for name in names {
            try Data([1, 2, 3]).write(to: root.appending(component: name, directoryHint: .notDirectory))
        }
        let scan = try await OldInstallerScanner().scan(directory: root, age: .all)
        let byName = Dictionary(uniqueKeysWithValues: scan.installers.map { ($0.name, ReviewedCleanupFile.installer($0, scan)) })
        return (root, try names.map { try #require(byName[$0]) })
    }

    @Test func eachReviewRowCarriesItsHomePathSizeActionAndRisk() async throws {
        let gradle = Self.finding("gradle", ".gradle/wrapper/dists/gradle-7.6") { .trash([$0]) }
        let wget = Self.finding("wget", "Library/Caches/Homebrew/wget", action: { _ in .brew(.cleanup("wget")) },
                                risk: .medium, detector: .homebrew)

        let trash = CleanupReviewItem(finding: gradle, home: Self.home)
        #expect(trash.paths == ["~/.gradle/wrapper/dists/gradle-7.6"])
        #expect(trash.sizeText == CleanupPresentation.confirmation(for: gradle, home: Self.home).sizeText)
        #expect(trash.action == CleanupPresentation.confirmation(for: gradle, home: Self.home).action)
        #expect(withLanguage(.pl) { CleanupReviewItem(finding: gradle, home: Self.home).risk } == "Ryzyko: niskie")

        let brew = CleanupReviewItem(finding: wget, home: Self.home)
        #expect(brew.action.contains("brew") && brew.action.contains("wget"), "the exact brew command")
        #expect(withLanguage(.pl) { CleanupReviewItem(finding: wget, home: Self.home).risk } == "Ryzyko: średnie")

        let fixture = try await Self.installers(["Old.dmg"]); defer { try? FileManager.default.removeItem(at: fixture.root) }
        let file = CleanupReviewItem(file: fixture.files[0], home: fixture.root.deletingLastPathComponent())
        #expect(file.paths == ["~/" + fixture.root.lastPathComponent + "/Old.dmg"])
        #expect(file.sizeText == ByteCountFormatter.string(fromByteCount: 3, countStyle: .file))
        #expect(withLanguage(.pl) { CleanupReviewItem(file: fixture.files[0], home: Self.home).action } == "Przenieś do Kosza")
        #expect(withLanguage(.pl) { CleanupReviewItem(file: fixture.files[0], home: Self.home).risk } == "Ryzyko: niskie")
    }

    @Test func theTakeoverWarningAndTheHighRiskLineAreRedAndTheConfirmIsTheOnlyRedButton() throws {
        let risky = Self.finding("claude", ".local/share/claude/versions/2.1.318", action: { .trash([$0]) }, risk: .high)
        let calm = Self.finding("gradle", ".gradle/wrapper/dists/gradle-7.6", action: { .trash([$0]) })
        #expect(CleanupReviewItem(finding: risky, home: Self.home).isHighRisk)
        #expect(!CleanupReviewItem(finding: calm, home: Self.home).isHighRisk)

        let sheet = try PackageSourceLocator.read("Sources/MacUpdater/CleanupConfirmationSheet.swift")
        #expect(sheet.contains("WegaConfirmationSheet("))
        #expect(sheet.contains("role: .destructive"))
        #expect(sheet.contains(".foregroundStyle(item.isHighRisk ? Color.wegaDanger : Color.secondary)"))
        let takeover = try #require(sheet.range(of: "if let takeover = item.takeover")).upperBound
        #expect(sheet[takeover...].prefix(300).contains(".foregroundStyle(Color.wegaDanger)"))
        #expect(!sheet.contains(".tint(Color.wegaDanger)"), "the shared sheet draws the one red button")
        #expect(!sheet.contains(".borderedProminent"))
        #expect(!sheet.contains("WegaHead") && !sheet.contains("EmptyHero"), "no Wega in a removal confirmation")
    }

    @Test func itemsHiddenBySearchAreListed() throws {
        let gradle = Self.finding("gradle", ".gradle/wrapper/dists/gradle-7.6") { .trash([$0]) }
        let wget = Self.finding("wget", "Library/Caches/Homebrew/wget", action: { _ in .brew(.cleanup("wget")) }, detector: .homebrew)
        let report = Self.report([gradle, wget])
        var selection = CleanupSelection(pill: .tools)
        selection.toggle(gradle.id)
        selection.toggle(wget.id)

        let searched = CleanupToolsReview(report: report, home: Self.home, mapEnabled: false, search: "gradle-7.6", inspectedTool: nil)
        #expect(!searched.cards.flatMap { $0.group.rows }.contains { $0.findingID == wget.id }, "search hides wget")

        let listed = CleanupReviewList.findings(selected: selection, in: report, home: Self.home, mapEnabled: false)
        #expect(Set(listed.map(\.id)) == [gradle.id, wget.id])
    }

    @Test func continueIsDisabledUntilTheInUseToggleIsOn() {
        let processes = [CleanupProcess(pid: 42, name: "java", executablePath: "/usr/bin/java", arguments: [])]
        let item = Self.finding("gradle", ".gradle/wrapper/dists/gradle-7.6") { .trash([$0]) }
        let paused = CleanupPausedBatch(
            stop: CleanupBatchStop(finding: item, outcome: .needsInUseAcknowledgement(processes)),
            remaining: [], removedCount: 1, removedAny: true
        )
        let stage = CleanupReviewStage(submitted: true, isIdle: true, paused: paused)
        #expect(stage == .inUse(paused))
        #expect(!stage.canConfirm(isIdle: true, acknowledged: false))
        #expect(stage.canConfirm(isIdle: true, acknowledged: true))
        #expect(!stage.canConfirm(isIdle: false, acknowledged: true), "only an idle store can resume")
        #expect(withLanguage(.pl) { stage.confirmTitle(review: "Posprzątaj") } == "Kontynuuj")
        #expect(withLanguage(.en) { stage.confirmTitle(review: "Posprzątaj") } == "Continue")
    }

    @Test func theSheetClosesOnlyWhenTheBatchHasEnded() {
        #expect(CleanupReviewStage(submitted: false, isIdle: true, paused: nil) == .review)
        #expect(CleanupReviewStage(submitted: false, isIdle: true, paused: nil).canConfirm(isIdle: true, acknowledged: false))
        #expect(CleanupReviewStage(submitted: true, isIdle: false, paused: nil) == .working)
        #expect(!CleanupReviewStage.working.canConfirm(isIdle: false, acknowledged: true))
        #expect(CleanupReviewStage(submitted: true, isIdle: true, paused: nil) == .finished)
        #expect(CleanupReviewStage.finished.closesSheet)
        #expect(!CleanupReviewStage.working.closesSheet && !CleanupReviewStage.review.closesSheet)
    }

    @Test func theCountLineShowsTheRemovedCountInPolishAndEnglish() {
        let tools = CleanupBatchResult(removedCount: 3, stop: nil)
        #expect(withLanguage(.pl) { CleanupBatchLines(tools: tools).removed } == "Posprzątane: 3 pozycje")
        #expect(withLanguage(.en) { CleanupBatchLines(tools: tools).removed } == "Cleaned up: 3 items")
        #expect(CleanupBatchLines(tools: tools).stopped == nil)
        #expect(withLanguage(.pl) { CleanupBatchLines(files: .completed(trashed: 1)).removed } == "Posprzątane: 1 pozycja")
        #expect(withLanguage(.en) { CleanupBatchLines(files: .completed(trashed: 1)).removed } == "Cleaned up: 1 item")
        #expect(CleanupBatchLines(tools: nil) == CleanupBatchLines(removed: nil, stopped: nil))
        #expect(CleanupBatchLines(files: .completed(trashed: 0)).removed == nil)

        let item = Self.finding("gradle", ".gradle/wrapper/dists/gradle-7.6") { .trash([$0]) }
        let cancelled = CleanupBatchResult(
            removedCount: 2, stop: CleanupBatchStop(finding: item, outcome: .needsInUseAcknowledgement([]))
        )
        #expect(CleanupBatchLines(tools: cancelled).stopped == nil, "a cancelled in-use step is not an error")
        #expect(withLanguage(.pl) { CleanupBatchLines(tools: cancelled).removed } == "Posprzątane: 2 pozycje")
    }

    @Test func aStoppedBatchShowsTheCalmErrorNamingTheItem() {
        let item = Self.finding("gradle", ".gradle/wrapper/dists/gradle-7.6") { .trash([$0]) }
        let tools = CleanupBatchResult(removedCount: 0, stop: CleanupBatchStop(finding: item, outcome: .changedSinceScan))
        let files = CleanupFileBatchResult.stopped(
            trashed: 1, at: CleanupFileBatchStop(name: "Old.dmg", message: tr("Nie udało się przenieść pozycji do Kosza. Sprawdź aktualny wynik skanu."))
        )
        for language in [AppLanguage.pl, .en] {
            let toolLine = withLanguage(language) { CleanupBatchLines(tools: tools).stopped }
            let fileLine = withLanguage(language) { CleanupBatchLines(files: files).stopped }
            for line in [toolLine, fileLine] {
                let text = line ?? ""
                #expect(!text.isEmpty)
                #expect(!text.contains("Ups") && !text.contains("Hau") && !text.contains("Oops") && !text.contains("Woof"))
            }
            #expect(toolLine?.contains("gradle") == true)
            #expect(fileLine?.contains("Old.dmg") == true)
        }
        #expect(withLanguage(.pl) { CleanupBatchLines(tools: tools).stopped } == CleanupSelection.stoppedLine(
            item: "gradle", message: withLanguage(.pl) { CleanupPresentation.outcomeMessage(.changedSinceScan) ?? "" }
        ))
        #expect(CleanupBatchLines(tools: tools).removed == nil)
        #expect(withLanguage(.pl) { CleanupBatchLines(files: files).removed } == "Posprzątane: 1 pozycja")
    }
}
