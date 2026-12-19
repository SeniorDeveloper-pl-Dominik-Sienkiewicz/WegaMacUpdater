import Foundation
import Testing
@testable import WegaMacUpdater

@MainActor
struct UpdateRowMeasurementTests {
    @Test func repeatedPlacementDoesNotRemeasureCellsOrReuseStaleHeights() {
        var layout = UpdateTableGeometry()
        var cache = UpdateTableGeometry.Cache()
        var probes = 0
        func measure(_ width: CGFloat) -> CGFloat {
            layout.measure(width: width, cache: &cache) { index, _ in
                probes += 1
                return index == 4 ? 25 : 20
            }.height
        }

        #expect(measure(740) == 25)
        #expect(measure(740) == 25)
        #expect(probes == 7)
        #expect(measure(410) == 20 + 25 + UpdateTableGeometry.spacing)
        #expect(probes == 14)
        layout.columns.showSource = false
        #expect(measure(410) == 20)
        #expect(probes == 20)
        layout.columns.showInstalled = false
        #expect(measure(410) == 20)
        #expect(probes == 25)
        layout.spansVersions = true
        #expect(measure(410) == 20)
        #expect(probes == 31)
        cache = .init()
        let refreshed = layout.measure(width: 410, cache: &cache) { _, _ in 55 }
        #expect(refreshed.height == 55)
    }
}
