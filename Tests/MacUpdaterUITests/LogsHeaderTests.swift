import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@Suite("Logi header") @MainActor
struct LogsHeaderTests {
    private static func view() throws -> String {
        try PackageSourceLocator.read("Sources/MacUpdater/LogsView.swift")
    }

    @Test func reportingABugIsTheOnePrimaryAction() throws {
        let view = try Self.view()
        #expect(view.components(separatedBy: "ToolMiniBandAction(title: tr(\"Zgłoś błąd…\"))").count == 2)
        #expect(!view.contains("WegaPrimaryButtonStyle"))
        #expect(!view.contains(".borderedProminent"))
        for secondary in ["Pokaż w Finderze", "Kopiuj", "Eksportuj diagnostykę"] {
            let label = try #require(view.range(of: "tr(\"\(secondary)\")"))
            #expect(view[label.upperBound...].prefix(300).contains("WegaSecondaryButtonStyle()"), Comment(rawValue: secondary))
        }
    }

    @Test func clearingTheLogStillAsksFirst() throws {
        let view = try Self.view()
        #expect(view.contains("Button { confirmingClear = true }"))
        #expect(view.contains(".confirmationDialog(tr(\"Wyczyścić logi?\"), isPresented: $confirmingClear)"))
        #expect(view.contains("Button(tr(\"Wyczyść\"), role: .destructive) { clearLog() }"))
        let clear = try #require(view.range(of: "Button { confirmingClear = true }"))
        #expect(!view[clear.upperBound...].prefix(120).contains("clearLog()"), "the trash button only opens the dialog")
    }

    @Test func theLevelPillsCoverEveryLevelAndReplaceThePicker() throws {
        let view = try Self.view()
        #expect(!view.contains(".pickerStyle(.segmented)"))
        #expect(view.contains("ForEach(LogLevelFilter.allCases)"))
        #expect(view.contains("WegaPill(label: level.label, value: level, selection: $filter)"))
        #expect(LogLevelFilter.allCases.count == 3)
        #expect(Set(LogLevelFilter.allCases.map(\.label)).count == LogLevelFilter.allCases.count)
    }

    @Test func theEmptyStatesAreHeadOnlyHeroesAndTheListKeepsItsSelection() throws {
        let view = try Self.view()
        #expect(!view.contains("WegaFull("))
        #expect(view.contains("EmptyHero("))
        #expect(view.contains("List(visible, selection: $selection)"))
        #expect(view.contains("ToolMiniBand("))
        #expect(!view.contains(".material"), "log rows draw no material")
    }
}
