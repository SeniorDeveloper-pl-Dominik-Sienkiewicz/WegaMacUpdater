import Foundation
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Odinstaluj screen built from the shared pieces") @MainActor
struct UninstallScreenPinTests {
    private static func view() throws -> String {
        try PackageSourceLocator.read("Sources/MacUpdater/UninstallView.swift")
    }

    private static func slice(of view: String, from start: String, to end: String) throws -> Substring {
        let lower = try #require(view.range(of: start)).lowerBound
        let upper = try #require(view.range(of: end, range: lower..<view.endIndex)).upperBound
        return view[lower..<upper]
    }

    @Test func theSelectionBasketAndTheDangerHeaderButtonAreGone() throws {
        let view = try Self.view()
        #expect(!view.contains("UninstallSelectionBasket("))
        #expect(!view.contains("Color.wegaDanger"), "the danger tint belongs to the review sheet's confirm button only")
        #expect(!view.contains("NAZWA · WERSJA · ŹRÓDŁO"))
        #expect(!view.contains("Text(trp(\"%@ aplikacji\""), "the count lives on the Wszystkie pill")
        #expect(view.contains("count: pill == .all ? appRows.count : nil"))
        #expect(!FileManager.default.fileExists(atPath: PackageSourceLocator.packageRoot()
            .appendingPathComponent("Sources/MacUpdater/UninstallSelectionBasket.swift").path))
    }

    @Test func theScreenIsTheMiniBandOverPillsAndFamilyRows() throws {
        let view = try Self.view()
        #expect(view.contains("ToolMiniBand("))
        #expect(view.contains("ToolMiniBandLayout.isCollapsed(availableHeight:"))
        #expect(view.contains("UninstallSelectionSummary(selected: targets, footprints: currentFootprints)"),
                "the band counts every selected app, also those hidden by search or by the pill")
        #expect(view.contains("WegaFamilyRow("))
        let pills = try Self.slice(of: view, from: "private var pillRow: some View", to: "private var effectsCaption")
        let normal = try #require(pills.range(of: "if duplicateBundleIdentifier == nil {"))
        let duplicate = try #require(pills.range(of: "} else {", range: normal.upperBound..<pills.endIndex))
        let normalBranch = pills[normal.upperBound..<duplicate.lowerBound]
        #expect(normalBranch.contains("ForEach(UninstallFilter.allCases"))
        #expect(normalBranch.contains("WegaPill("))
        #expect(normalBranch.contains("trf(\"%@ z %@ zaznaczonych\", \"\\(visibleSelectedCount)\", \"\\(selectableCount)\")"))
        #expect(pills[duplicate.upperBound...].contains("Button(tr(\"Wszystkie aplikacje\"), action: onEndDuplicateReview)"))
        #expect(view.contains("trf(\"Kilka kopii aplikacji %@\""), "the band names the duplicate review")
    }

    @Test func theViewStartsTheSharedInventoryReadWhenItIsNeeded() throws {
        let view = try Self.view()
        for store in ["scanStore: ScanStore", "migration: MigrationStore", "cleanup: CleanupStore", "inventory: InventoryStore"] {
            #expect(view.contains("@EnvironmentObject private var \(store)"), "\(store)")
        }
        #expect(!view.contains("InventoryStore()"), "one InventoryStore, the app's")
        #expect(view.contains(
            "InventoryChangeStamp.current(scan: scanStore, migration: migration, cleanup: cleanup, menuBar: MenuBarAgent.shared)"
        ))
        #expect(view.contains("if inventory.needsRead(given: changes) {"))
        #expect(view.contains("await inventory.scan(model: model, changes: changes) { state in onWegaState?(state) }"))
        #expect(view.contains("await inventory.measureFootprints(for: read)"))
        #expect(view.contains(".task(id: Self.footprintRead(of: inventory)) {"),
                "entering the screen measures the sizes; \"Duże\" no longer waits for Spis aplikacji's disk sort")
        #expect(!view.contains("measuresFootprints"))
    }

    @Test func aFailedScanIsAnErrorBannerUnderAHeadlessBand() throws {
        let view = try Self.view()
        let failed = try Self.slice(of: view, from: "} else if listState == .scanFailed {", to: "} else if listState == .empty {")
        #expect(failed.contains(
            "ErrorBanner(message: tr(\"Nie udało się odczytać listy zainstalowanych aplikacji. Spróbuj ponownie.\"))"
        ))
        #expect(!failed.contains("EmptyHero("))
        #expect(!view.contains("title: tr(\"Skan się nie powiódł\")"))
        #expect(UninstallView.bandState(for: .scanFailed) == .failed)
        #expect(UninstallView.bandState(for: .scanFailed).headPose == nil)
        #expect(UninstallView.bandState(for: .loading).isScanning)
        #expect(UninstallView.bandState(for: .empty) == .empty)
        #expect(UninstallView.bandState(for: .populated) == .calm)
    }

    @Test func aFailedScanShowsExactlyOneErrorBanner() throws {
        let view = try Self.view()
        #expect(view.components(separatedBy: "ErrorBanner(").count - 1 == 2)
        #expect(view.contains("if let scanError, !appRows.isEmpty {"),
                "the partial-scan banner shows only over rows; with none the failure banner says it alone")
    }

    @Test func refreshStaysAVisibleSecondaryButtonInThePillRow() throws {
        let view = try Self.view()
        let pills = try Self.slice(of: view, from: "private var pillRow: some View", to: "private var effectsCaption")
        let refresh = try Self.slice(of: String(pills), from: "Button { Task { await refresh() } } label: {",
                                     to: ".disabled(isLoading || isUninstalling || isPreparingDialog)")
        #expect(refresh.contains("Label(tr(\"Odśwież\"), systemImage: \"arrow.clockwise\")"))
        #expect(refresh.contains(".buttonStyle(WegaSecondaryButtonStyle())"))
    }

    @Test func theCompanionCardStepsAsideOnAFailedScanAnEmptyListAndAScan() throws {
        #expect(UninstallView.hidesCompanion(.failed))
        #expect(UninstallView.hidesCompanion(.empty))
        #expect(UninstallView.hidesCompanion(.scanning(progress: nil)))
        #expect(!UninstallView.hidesCompanion(.calm))
        #expect(try Self.view().contains(".wegaCompanionHidden(Self.hidesCompanion(bandState))"))
    }
}
