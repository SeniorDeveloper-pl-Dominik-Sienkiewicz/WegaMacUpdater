struct CleanupSpaceChange {
    private var baseline: Int64?
    private(set) var available: Int64?
    private(set) var delta: Int64?

    mutating func record(_ bytes: Int64?) {
        available = bytes.flatMap { $0 >= 0 ? $0 : nil }
        delta = available.flatMap { current in baseline.map { current - $0 } }
        if baseline == nil { baseline = available }
    }
}
