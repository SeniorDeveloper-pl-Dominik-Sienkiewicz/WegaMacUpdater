/// What Space or Return does on a focused row.
enum AIToolsRowPress: Equatable { case open, tick }

/// The keyboard of the lists of „Narzędzia AI”, the same as on „Aktualizacje”: one Tab stop for a
/// list, the arrows between its rows, Return to open the details and Space to tick.
enum AIToolsRowKeys {
    /// The stop is the row focus was last on, or the first row when that one is gone.
    static func isTabStop<ID: Equatable>(_ id: ID, in ids: [ID], stop: ID?) -> Bool {
        id == stop.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first
    }

    /// The stop of a list that draws only some of its rows: a row that is not drawn cannot take focus,
    /// so the first drawn one stands in for it.
    static func stop<ID: Hashable>(in ids: [ID], last: ID?, drawn: Set<ID>) -> ID? {
        if let last, ids.contains(last), drawn.contains(last) || drawn.isDisjoint(with: ids) { return last }
        return ids.first(where: drawn.contains) ?? ids.first
    }

    /// `nil` at the edge of the list, so the key press falls through.
    static func neighbour<ID: Equatable>(of id: ID, in ids: [ID], offset: Int) -> ID? {
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return nil }
        return ids[index + offset]
    }

    static func press(isSpace: Bool, canTick: Bool) -> AIToolsRowPress {
        isSpace && canTick ? .tick : .open
    }
}
