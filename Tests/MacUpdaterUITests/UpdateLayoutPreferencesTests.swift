import Testing
import Foundation
@testable import WegaMacUpdater

@MainActor
struct UpdateLayoutPreferencesTests {
    @Test func savedLayoutPreservesIndependentOrderingGroupsAndVisibility() {
        var table = UpdateTableState()
        table.sort(by: .source)
        table.sort(by: .source)
        table.toggle(.cli)
        table.layout.density = .compact
        table.layout.showInstalled = false
        table.layout.showSource = false
        table.layout.adjust(.name, by: 38, width: 820)
        let restored = UpdateTableState.restore(table.encoded)
        #expect(restored.column == .source)
        #expect(!restored.ascending)
        #expect(restored.collapsed == [.cli])
        #expect(restored.layout == table.layout)
        #expect(restored.layout.density == .compact)
        #expect(UpdateTableState.restore(Data("malformed".utf8)) == UpdateTableState())
    }

    @Test func shrinkingTheWindowKeepsWarningsSelectionAndMenuWithinBounds() {
        var layout = UpdateColumnLayout()
        let original = layout.widths(for: 820)
        layout.adjust(.name, by: 64, width: 820)
        #expect(layout.widths(for: 820)[1] > original[1])
        for installed in [true, false] {
            layout.showInstalled = installed
            for source in [true, false] {
                layout.showSource = source
                for width: CGFloat in [300, 410, 525, 1400] {
                    for change: CGFloat in [-9999, 9999] {
                        layout.adjust(.name, by: change, width: width)
                        let widths = layout.widths(for: width)
                        #expect(widths[0] == WegaLayout.queueCircleSize)
                        #expect(widths[1] >= 80)
                        #expect((widths[2] > 0) == installed)
                        #expect(widths[3] >= 36)
                        #expect((widths[4] > 0) == (source && width >= UpdateTableGeometry.compactThreshold))
                        #expect(widths[5] == 32 && widths[6] == 28)
                        let gaps = CGFloat(widths.filter { $0 > 0 }.count - 1) * UpdateTableGeometry.spacing
                        #expect(abs(widths.reduce(0, +) + gaps - width) < 0.01)
                    }
                }
            }
        }
    }
}
