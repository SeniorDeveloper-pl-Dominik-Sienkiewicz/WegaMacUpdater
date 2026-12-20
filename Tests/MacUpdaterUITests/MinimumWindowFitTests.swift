import AppKit
import MacUpdaterCore
import SwiftUI
import Testing
@testable import WegaMacUpdater

/// R7 — at the window's 980×640 minimum, in Polish, every tool's top region fits its detail
/// column without truncation: no view there asks for more width than the column offers.
///
/// The detail column is 740 pt: the 980 pt window less the 240 pt sidebar
/// (`navigationSplitViewColumnWidth(240)`); the inspector presents on Updates only. The band and
/// the pill row sit 16 pt in from each edge, which leaves them 708 pt. At 640 pt the detail
/// column is 588 pt tall, under `miniBandCollapseThreshold`, so the band is the collapsed one.
@Suite("Minimum window fit") @MainActor
struct MinimumWindowFitTests {
    static let detailWidth: CGFloat = WegaLayout.windowMinWidth - 240
    static let rowWidth: CGFloat = detailWidth - 2 * 16

    /// Each tool's collapsed band with its longest Polish summary and its button title.
    enum Tool: String, CaseIterable, CustomTestStringConvertible {
        case cleanup, uninstall, inventory, logs, rollback, migration

        var testDescription: String { rawValue }

        var title: String {
            switch self {
            case .cleanup:   tr("Porządki")
            case .uninstall: tr("Odinstaluj aplikacje")
            case .inventory: tr("Spis aplikacji")
            case .logs:      tr("Logi")
            case .rollback:  tr("Cofnij aktualizacje")
            case .migration: tr("Do Homebrew")
            }
        }

        /// The summaries the band can show, each with the button it shows beside it, the longest
        /// Polish counts filled in.
        var lines: [(summary: String, action: String?)] {
            switch self {
            case .cleanup:
                [(trp("%@ zaznaczone", 124) + " · " + trf("co najmniej %@", "12,4 GB"), tr("Przejrzyj i posprzątaj")),
                 (tr("Jeszcze nie sprawdzone"), tr("Sprawdź narzędzia"))]
            case .uninstall:
                [(trf("%@ · razem %@", trp("Zaznaczone %@ aplikacji", 124), trf("co najmniej %@", "12,4 GB")),
                  tr("Przejrzyj i odinstaluj")),
                 (trf("Kilka kopii aplikacji %@", "Microsoft Outlook"), tr("Przejrzyj i odinstaluj"))]
            case .inventory:
                [(trf("%@ · %@ z Homebrew · %@ do aktualizacji", trp("%@ aplikacji", 248), "120", "17"),
                  tr("Sprawdź aktualizacje")),
                 (tr("Czytam dane aplikacji…"), tr("Sprawdź aktualizacje"))]
            case .logs:
                [(trf("Wpisy: %@ · błędy: %@", "1000", "120"), tr("Zgłoś błąd…"))]
            case .rollback:
                [(trf("Czekające kopie: %@ · najbliższa wygasa %@", "12", "30 wrz 2026"), nil)]
            case .migration:
                [(tr("Jeszcze nie sprawdzone"), tr("Skanuj /Applications")),
                 (trp("Zeskanowano /Applications · znalazłam %@ aplikacji poza zarządzaniem", 148), tr("Skanuj ponownie"))]
            }
        }
    }

    private static func idealWidth<V: View>(_ view: V) -> CGFloat {
        NSHostingView(rootView: view.fixedSize()).fittingSize.width
    }

    @Test(arguments: Tool.allCases)
    func theCollapsedBandFitsOneFortyFourPointLineAtTheMinimumWindow(tool: Tool) {
        withLanguage(.pl) {
            for (summary, action) in tool.lines {
                let band = ToolMiniBand(
                    title: tool.title, summary: summary,
                    action: action.map { ToolMiniBandAction(title: $0, perform: {}) },
                    state: .calm, isCollapsed: true
                )
                let ideal = Self.idealWidth(band)
                let framed = NSHostingView(rootView: band.frame(width: Self.rowWidth)).fittingSize
                #expect(ideal <= Self.rowWidth, "\(summary): \(ideal) pt in \(Self.rowWidth) pt")
                #expect(framed.height == WegaLayout.miniBandCollapsedHeight, "\(summary): \(framed.height) pt")
            }
        }
    }

    /// Logs is left to `everyPillRowFitsItsLine`: its toolbar is a `ViewThatFits`, whose ideal
    /// width is its widest variant, so the screen's ideal width says nothing about 740 pt.
    @Test func theCleanupAndUninstallScreensFitTheDetailColumn() {
        withLanguage(.pl) {
            let screens: [(String, AnyView)] = [
                ("Porządki", AnyView(CleanupView(onWegaState: { _ in })
                    .environmentObject(InventoryStore(operations: OperationCoordinator()))
                    .environmentObject(Self.inertCleanup()))),
                ("Odinstaluj", AnyView(UninstallView()
                    .environmentObject(AppViewModel())
                    .environmentObject(InventoryStore(operations: OperationCoordinator()))
                    .environmentObject(ScanStore())
                    .environmentObject(MigrationStore())
                    .environmentObject(Self.inertCleanup()))),
            ]
            for (name, screen) in screens {
                let width = NSHostingView(rootView: screen).fittingSize.width
                #expect(width <= Self.detailWidth, "\(name): \(width) pt in \(Self.detailWidth) pt")
            }
        }
    }

    /// The pill rows with the controls that share their line, as each screen builds them; for
    /// Logs, the two lines its toolbar falls back to when the one-line variant does not fit.
    @Test func everyPillRowFitsItsLine() {
        withLanguage(.pl) {
            let cleanup = HStack(spacing: 8) {
                ForEach(CleanupPage.allCases, id: \.self) { page in
                    WegaPill(label: page.pill.title, value: page, selection: .constant(CleanupPage.tools))
                }
            }
            let uninstall = HStack(spacing: 8) {
                ForEach(UninstallFilter.allCases, id: \.self) { pill in
                    WegaPill(label: pill.title, count: pill == .all ? 1248 : nil, value: pill, selection: .constant(UninstallFilter.all))
                }
                Spacer(minLength: 8)
                secondaryButton(tr("Zaznacz widoczne"), symbol: "checkmark.circle")
                secondaryButton(tr("Odśwież"), symbol: "arrow.clockwise")
            }
            let logPills = HStack(spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(LogLevelFilter.allCases) { level in
                        WegaPill(label: level.label, value: level, selection: .constant(LogLevelFilter.all))
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "trash").frame(minWidth: WegaLayout.pillHeight, minHeight: WegaLayout.pillHeight)
            }
            let logActions = HStack(spacing: 8) {
                secondaryButton(tr("Pokaż w Finderze"), symbol: "folder")
                secondaryButton(tr("Kopiuj"), symbol: "doc.on.doc")
                secondaryButton(tr("Eksportuj diagnostykę"), symbol: "shippingbox")
            }
            let rows = [("Porządki", Self.idealWidth(cleanup)), ("Odinstaluj", Self.idealWidth(uninstall)),
                        ("Logi, filtry", Self.idealWidth(logPills)), ("Logi, akcje", Self.idealWidth(logActions))]
            for (name, width) in rows {
                #expect(width <= Self.rowWidth, "\(name): \(width) pt in \(Self.rowWidth) pt")
            }
        }
    }

    private func secondaryButton(_ title: String, symbol: String) -> some View {
        Button {} label: { Label(title, systemImage: symbol) }.buttonStyle(WegaSecondaryButtonStyle())
    }

    /// The Spis header with its widest menu title, "Sortuj: Aktualizacja", above the card.
    @Test func theSortHeaderFitsTheCardWidth() {
        withLanguage(.pl) {
            var layout = InventoryLayout()
            layout.order = .key(.updateDate)
            layout.ascending = false
            let header = InventoryView.SortHeader(
                layout: .constant(layout), width: Self.rowWidth - 44, footprintScope: ""
            )
            let width = Self.idealWidth(header)
            #expect(width <= Self.rowWidth, "\(width) pt in \(Self.rowWidth) pt")
        }
    }

    /// The screen reads the store; nothing here may touch the real report or PATH.
    private static func inertCleanup() -> CleanupStore {
        let path = CleanupPathSnapshot(entries: [], ignoredEntries: [], shell: nil, capturedAt: nil, isApproximate: true)
        return CleanupStore(dependencies: CleanupStoreDependencies(
            home: URL(fileURLWithPath: "/Users/minimum-window-test"), coordinator: OperationCoordinator(),
            readPath: { .failed }, approximatePath: { path }, scan: { _ in throw CancellationError() },
            remove: { _ in .notRemovable }, loadReport: { nil }, saveReport: { _ in }, loadPath: { nil }, savePath: { _ in }
        ))
    }
}
