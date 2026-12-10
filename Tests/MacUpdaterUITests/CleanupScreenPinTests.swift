import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Porządki screen built from the shared pieces") @MainActor
struct CleanupScreenPinTests {
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private static func finding(_ tool: String, _ path: String, status: CleanupStatus = .unused, action: CleanupAction,
                                keep: CleanupKeep? = nil, detector: CleanupDetectorID = .gradle) -> CleanupFinding {
        let url = URL(filePath: path, directoryHint: .notDirectory)
        return CleanupFinding(
            detector: detector, tool: tool, path: url, realpath: url, source: nil, version: nil, size: 2_000_000,
            status: status, reason: .unusedGradleDistribution, action: action, risk: .low,
            bucket: action == .none ? .excluded : .needsDecision, identity: nil,
            candidate: keep.map {
                CleanupCandidate(pathRole: .shadowed, removal: action, removalSize: 2_000_000, dependents: [], processes: [], keep: $0)
            }
        )
    }

    private static func review(_ findings: [CleanupFinding]) -> CleanupToolsReview {
        let path = CleanupPathSnapshot(entries: ["/usr/bin"], ignoredEntries: [], shell: nil, capturedAt: nil, isApproximate: true)
        let report = CleanupReport(createdAt: .now, path: path, findings: findings, notes: [], skippedProtected: [])
        return CleanupToolsReview(report: report, home: home, mapEnabled: false, search: "", inspectedTool: nil)
    }

    @Test func theScreenUsesTheMiniBandAndPillsInsteadOfASegmentedPickerOrASniffingScene() throws {
        let view = try PackageSourceLocator.read("Sources/MacUpdater/CleanupView.swift")
        #expect(view.contains("ToolMiniBand("))
        #expect(view.contains("WegaPill("))
        #expect(view.contains("ToolMiniBandLayout.isCollapsed(availableHeight:"))
        #expect(!view.contains(".pickerStyle(.segmented)"))
        #expect(!view.contains("SniffingScene("))
        #expect(view.contains(".wegaCompanionHidden("))
    }

    @Test func everyCleanupListDrawsFamilyRows() throws {
        for file in ["CleanupView", "CleanupFileReviewView", "CleanupInstallerReviewView"] {
            let source = try PackageSourceLocator.read("Sources/MacUpdater/\(file).swift")
            #expect(source.contains("WegaFamilyRow("), "\(file)")
        }
        let installers = try PackageSourceLocator.read("Sources/MacUpdater/CleanupInstallerReviewView.swift")
        #expect(installers.contains("WegaCard"), "the installer list sits on the shared card")
    }

    @Test func aCircleIsOfferedOnlyWhereTheSelectionSaysTheItemIsSelectable() throws {
        let gradle = Self.finding("gradle", "/cache/gradle", action: .trash([URL(filePath: "/cache/gradle")]))
        let wget = Self.finding("wget", "/cache/wget", action: .brew(.cleanup("wget")), detector: .homebrew)
        let unlink = Self.finding("old", "/usr/local/bin/old", action: .command("unlink /usr/local/bin/old"), detector: .homebrew)
        let info = Self.finding("jdk", "/Library/Java/jdk", action: .none, detector: .runtimeVersions)
        let review = Self.review([gradle, wget, unlink, info])

        #expect(Set(review.selectable.map { $0.id }) == [gradle.id, wget.id])
        let rows = review.cards.flatMap { $0.group.rows }
        for row in rows {
            let expected = row.finding.flatMap(CleanupSelection.item(for:))
            if let item = CleanupToolsReview.selectableItem(for: row) {
                #expect(item == expected)
            }
        }
        #expect(rows.contains { $0.findingID == unlink.id && CleanupToolsReview.selectableItem(for: $0) == nil })
    }

    @Test func aKeptCopyOffersTheKeepRadioButNoCircle() {
        let kept = Self.finding("ollama", "/usr/local/bin/ollama", status: .active, action: .none, keep: .kept, detector: .pathDuplicates)
        let other = Self.finding("ollama", "/opt/homebrew/bin/ollama", status: .shadowed, action: .brew(.uninstallFormula("ollama")),
                                 keep: .notKept(keptPath: "/usr/local/bin/ollama"), detector: .pathDuplicates)
        let rows = CleanupPresentation.sections(
            CleanupReport(createdAt: .now, path: CleanupPathSnapshot(entries: [], ignoredEntries: [], shell: nil, capturedAt: nil, isApproximate: true),
                          findings: [kept, other], notes: [], skippedProtected: []),
            home: Self.home
        ).flatMap(\.rows)
        let keptRow = rows.first { $0.findingID == kept.id }
        let otherRow = rows.first { $0.findingID == other.id }
        #expect(keptRow?.keep == .kept)
        #expect(keptRow.flatMap(CleanupToolsReview.selectableItem(for:)) == nil)
        #expect(otherRow.flatMap(CleanupToolsReview.selectableItem(for:))?.id == other.id)
    }

    @Test func theBandOffersTheReviewOnlyWithSomethingSelectedAndNeverWhileScanning() {
        let selectable = [CleanupSelection.Item(id: "a", bytes: 2_000_000), CleanupSelection.Item(id: "b", bytes: nil)]
        var selection = CleanupSelection(pill: .tools)
        let none = CleanupBandContent(selection: selection, selectable: selectable, progress: nil, emptySummary: nil)
        #expect(none.state == .calm && !none.canReview)

        selection.toggle("a")
        let size = ByteCountFormatter.string(fromByteCount: 2_000_000, countStyle: .file)
        func one() -> CleanupBandContent {
            CleanupBandContent(selection: selection, selectable: selectable, progress: nil, emptySummary: nil)
        }
        #expect(one().canReview)
        #expect(withLanguage(.pl) { one().collapsedSummary } == "1 zaznaczone · \(size)")
        #expect(withLanguage(.en) { one().collapsedSummary } == "1 selected · \(size)")

        let scanning = CleanupBandContent(selection: selection, selectable: selectable, progress: "Skanuję…", emptySummary: nil)
        #expect(scanning.state == .scanning(progress: nil) && !scanning.canReview && scanning.summary == "Skanuję…")

        let empty = CleanupBandContent(selection: CleanupSelection(), selectable: [], progress: nil, emptySummary: "Nic")
        #expect(empty.state == .empty && empty.summary == "Nic" && !empty.canReview)
    }
}
