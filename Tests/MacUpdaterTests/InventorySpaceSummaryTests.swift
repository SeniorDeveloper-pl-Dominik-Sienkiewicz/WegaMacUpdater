import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Measured space across installations")
struct InventorySpaceSummaryTests {
    @Test func incompleteMeasurementsNeverBecomeZeroOrReclaimableSpace() {
        let summary = InventorySpaceSummary(sizes: [
            .init(bundleBytes: 120, cacheBytes: 30, dataBytes: 50, includesLibrary: true),
            .init(bundleBytes: 20, cacheBytes: nil, dataBytes: nil, includesLibrary: false),
            .init(bundleBytes: 90, cacheBytes: nil, dataBytes: 50, includesLibrary: true)
        ])
        #expect(summary.measured == 2)
        #expect(summary.bundleOnly == 1)
        #expect(summary.unavailable == 1)
        #expect(summary.totalBytes == 220)
        #expect(summary.cacheBytes == 30)
        #expect(summary.dataBytes == 50)
    }

    @Test func unknownIsDifferentFromMeasuredZero() {
        let bundle = InventoryFootprint(bundleBytes: 0, cacheBytes: nil, dataBytes: nil, includesLibrary: false)
        let summary = InventorySpaceSummary(sizes: [bundle])
        #expect(summary.totalBytes == 0)
        #expect(summary.cacheBytes == nil)
        #expect(summary.dataBytes == nil)
        #expect(InventorySpaceSummary(sizes: []).totalBytes == nil)
    }

    @Test func overflowDoesNotWrapOrEraseOtherComponents() {
        let size = InventoryFootprint(bundleBytes: .max - 1, cacheBytes: 1, dataBytes: 0, includesLibrary: true)
        let summary = InventorySpaceSummary(sizes: [size, size])
        #expect(summary.totalBytes == nil)
        #expect(summary.cacheBytes == 2)
        #expect(summary.dataBytes == 0)
    }
}
