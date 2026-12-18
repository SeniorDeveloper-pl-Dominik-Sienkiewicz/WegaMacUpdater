import AppKit
import MacUpdaterCore
import SwiftUI
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

/// The scope bar draws its five scopes as `WegaPill`s; where they do not fit it keeps falling
/// back to the pop-up menu it had before.
@Suite("Update scope bar pills") @MainActor
struct UpdateScopeBarPillsTests {
    private let counts = UpdateScopeCounts(apps: 7, cli: 5, security: 2, attention: 4)

    @Test func everyScopeIsReachableAsAPill() {
        var picked = UpdateFilter.all
        let selection = Binding(get: { picked }, set: { picked = $0 })
        let pills = UpdateScopePills(options: UpdateScopeOption.options(counts: counts), selection: selection)

        #expect(pills.pills.map(\.value) == [.all, .apps, .cli, .security, .attention])
        #expect(pills.pills.map(\.count) == [12, 7, 5, 2, 4])
        #expect(pills.pills.map(\.label) == [tr("Wszystkie"), tr("Aplikacje"), tr("Narzędzia CLI"), tr("Poprawki bezp."), tr("Wymaga uwagi")])
    }

    @Test func selectingAPillChangesTheBoundScope() {
        var picked = UpdateFilter.all
        let selection = Binding(get: { picked }, set: { picked = $0 })
        let pills = UpdateScopePills(options: UpdateScopeOption.options(counts: counts), selection: selection)

        selection.wrappedValue = .cli
        #expect(picked == .cli)
        #expect(pills.pills.filter(\.isActive).map(\.value) == [.cli])
    }

    @Test func theActivePillCarriesTheSelectedTraitAndTheOthersDoNot() {
        let selection = Binding.constant(UpdateFilter.apps)
        let pills = UpdateScopePills(options: UpdateScopeOption.options(counts: counts), selection: selection).pills
        let traits = pills.map { WegaPillAccessibility.traits(isActive: $0.isActive) }

        #expect(traits.filter { $0.contains(.isSelected) }.count == 1)
        #expect(pills.first { $0.isActive }?.value == .apps)
    }

    @Test func thePillsFallBackToTheMenuWhereTheyDoNotFit() throws {
        let bar = try PackageSourceLocator.read("Sources/MacUpdater/UpdateScopeBar.swift")
        let start = try #require(bar.range(of: "struct UpdateScopeBar: View"))
        let body = String(bar[start.upperBound...].prefix(1100))

        #expect(body.contains("ViewThatFits(in: .horizontal)"))
        #expect(body.contains("UpdateScopePills("))
        #expect(body.contains(".pickerStyle(.menu)"))
        #expect(!body.contains(".pickerStyle(.segmented)"))
    }
}
