package struct InventorySpaceSummary {
    package let measured: Int
    package let bundleOnly: Int
    package let unavailable: Int
    package let totalBytes: Int64?
    package let cacheBytes: Int64?
    package let dataBytes: Int64?

    package init(sizes: [InventoryFootprint]) {
        let complete = sizes.filter { $0.totalBytes != nil }
        let library = complete.filter(\.includesLibrary)
        measured = complete.count
        bundleOnly = complete.count - library.count
        unavailable = sizes.count - measured
        totalBytes = Self.sum(complete.compactMap(\.totalBytes))
        cacheBytes = Self.sum(library.compactMap(\.cacheBytes))
        dataBytes = Self.sum(library.compactMap(\.dataBytes))
    }

    private static func sum(_ values: [Int64]) -> Int64? {
        guard !values.isEmpty else { return nil }
        var result: Int64 = 0
        for value in values {
            guard value <= .max - result else { return nil }
            result += value
        }
        return result
    }
}
