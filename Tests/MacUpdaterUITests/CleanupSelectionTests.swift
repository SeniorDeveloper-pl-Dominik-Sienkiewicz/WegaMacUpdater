import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Porządki selection model")
struct CleanupSelectionTests {
    private static func finding(_ name: String, action: CleanupAction, size: Int64? = 1_000_000, keep: CleanupKeep? = nil) -> CleanupFinding {
        CleanupFinding(
            detector: .pathDuplicates, tool: name, path: URL(filePath: "/opt/\(name)"), realpath: nil, source: nil, version: nil,
            size: size, status: .active, reason: .noCopyKept, action: action, risk: .low, bucket: .safe, identity: nil,
            candidate: keep.map {
                CleanupCandidate(pathRole: .active, removal: action, removalSize: size, dependents: [], processes: [], keep: $0)
            }
        )
    }

    private static func item(_ id: String, _ bytes: Int64?) -> CleanupSelection.Item { .init(id: id, bytes: bytes) }

    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    @Test func onlyTrashableFindingsAreSelectable() {
        let url = URL(filePath: "/opt/tool")
        let trashable: [CleanupAction] = [.trash([url]), .trashBatch(parent: url, entries: [url]), .brew(.uninstallFormula("tool"))]
        for action in trashable {
            #expect(CleanupSelection.item(for: Self.finding("tool", action: action)) != nil)
        }
        let others: [CleanupAction] = [
            .command("rm x"), .instruction(.removeWithCreatingTool), .uninstallApp(name: "Tool", bundle: url), .none,
        ]
        for action in others {
            #expect(CleanupSelection.item(for: Self.finding("tool", action: action)) == nil)
        }
    }

    @Test func aCopyMarkedToKeepHasNoCircle() {
        let kept = Self.finding("ollama", action: .none, keep: .kept)
        let removable = Self.finding("ollama", action: .brew(.uninstallFormula("ollama")), keep: .notKept(keptPath: "/usr/local/bin/ollama"))
        #expect(CleanupSelection.item(for: kept) == nil)
        #expect(CleanupSelection.item(for: removable) != nil)
    }

    @Test func onlyFilesThatCanBeTrashedAreSelectable() {
        let url = URL(filePath: "/Users/me/Library/Developer/Xcode/Archives/App.xcarchive")
        #expect(CleanupSelection.item(id: url, bytes: 10, canTrash: true) == Self.item(url.path, 10))
        #expect(CleanupSelection.item(id: url, bytes: 10, canTrash: false) == nil)
    }

    @Test func summaryCountsSelectionAgainstSelectableItemsInBothLanguages() {
        let selectable = [Self.item("a", 1_000_000), Self.item("b", 2_000_000), Self.item("c", 3_000_000)]
        var selection = CleanupSelection(pill: .tools)
        selection.toggle("a")
        selection.toggle("b")
        let total = Self.size(3_000_000)
        #expect(withLanguage(.pl) { selection.summary(selectable: selectable) } == "2 zaznaczone z 3 · \(total) do odzyskania")
        #expect(withLanguage(.en) { selection.summary(selectable: selectable) } == "2 selected of 3 · \(total) to reclaim")
        selection.toggle("b")
        #expect(withLanguage(.pl) { selection.summary(selectable: selectable) } == "1 zaznaczone z 3 · \(Self.size(1_000_000)) do odzyskania")
    }

    @Test func anUnknownSizeTurnsTheTotalIntoALowerBound() {
        let selectable = [Self.item("a", 1_000_000), Self.item("b", nil)]
        var selection = CleanupSelection(pill: .tools)
        selection.toggle("a")
        selection.toggle("b")
        let total = Self.size(1_000_000)
        #expect(withLanguage(.pl) { selection.summary(selectable: selectable) } == "2 zaznaczone z 2 · co najmniej \(total) do odzyskania")
        #expect(withLanguage(.en) { selection.summary(selectable: selectable) } == "2 selected of 2 · at least \(total) to reclaim")
    }

    @Test func noTotalIsShownWhenNoSelectedSizeIsKnown() {
        let selectable = [Self.item("a", nil), Self.item("b", 5)]
        var selection = CleanupSelection(pill: .tools)
        #expect(withLanguage(.pl) { selection.summary(selectable: selectable) } == "0 zaznaczone z 2")
        selection.toggle("a")
        #expect(withLanguage(.pl) { selection.summary(selectable: selectable) } == "1 zaznaczone z 2")
        #expect(withLanguage(.en) { selection.summary(selectable: selectable) } == "1 selected of 2")
    }

    @Test func switchingPillsClearsTheSelectionButShowingTheSamePillDoesNot() {
        var selection = CleanupSelection(pill: .tools)
        selection.toggle("a")
        selection.show(.tools)
        #expect(selection.isSelected("a"))
        selection.show(.installers)
        #expect(selection.pill == .installers)
        #expect(!selection.isSelected("a"))
    }

    @Test func itemsHiddenBySearchStayInTheReviewListInOrder() {
        let all = [Self.item("a", 1), Self.item("b", 2), Self.item("c", 3)]
        var selection = CleanupSelection(pill: .tools)
        selection.toggle("c")
        selection.toggle("a")
        selection.toggle("gone")
        #expect(selection.selectedItems(in: all).map(\.id) == ["a", "c"])
    }

    @Test func theBatchErrorNamesTheItemAroundTheExistingMessageInBothLanguages() {
        #expect(withLanguage(.pl) { CleanupSelection.stoppedLine(item: "node", message: "Plik jest używany.") }
            == "Zatrzymałam się na „node”: Plik jest używany.")
        #expect(withLanguage(.en) { CleanupSelection.stoppedLine(item: "node", message: "The file is in use.") }
            == "I stopped at “node”: The file is in use.")
    }

    @Test func theSuccessLineAgreesWithTheCountInBothLanguages() {
        let polish = [1: "Posprzątane: 1 pozycja", 2: "Posprzątane: 2 pozycje", 5: "Posprzątane: 5 pozycji", 12: "Posprzątane: 12 pozycji"]
        for (count, line) in polish { #expect(withLanguage(.pl) { CleanupSelection.removedLine(count: count) } == line) }
        #expect(withLanguage(.en) { CleanupSelection.removedLine(count: 1) } == "Cleaned up: 1 item")
        #expect(withLanguage(.en) { CleanupSelection.removedLine(count: 3) } == "Cleaned up: 3 items")
    }

    @Test func theXcodePillReadsAfterXcodeInEnglish() {
        #expect(withLanguage(.pl) { CleanupPill.xcode.title } == "Po Xcode")
        #expect(withLanguage(.en) { CleanupPill.xcode.title } == "After Xcode")
    }
}
