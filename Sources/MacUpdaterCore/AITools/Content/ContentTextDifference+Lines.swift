import Foundation

extension ContentTextDifference {
    enum Edit: Equatable {
        case same(old: Int)
        case removed(old: Int)
        case added(new: Int)
    }

    /// One line as it stands in the file: a carriage return stays in `bytes`, and a last line without
    /// a newline differs from the same line with one.
    private struct Line: Hashable {
        let bytes: ArraySlice<UInt8>
        let isTerminated: Bool
    }

    /// Which line endings are written out, because the two sides differ in them.
    private struct Marks {
        let carriageReturn: Bool
        let missingNewline: Bool

        init(_ old: [Line], _ new: [Line]) {
            let endings = Set((old + new).lazy.filter(\.isTerminated).map { $0.bytes.last == 0x0D })
            carriageReturn = endings.count > 1
            missingNewline = !old.isEmpty && !new.isEmpty && old.last?.isTerminated != new.last?.isTerminated
        }
    }

    /// `mayShowKeptLines` when lines both sides have can stand in the content as removed and added.
    static func content(
        _ old: Side, _ new: Side, limits: Limits, budget: inout Budget
    ) -> (content: AIToolsFileText.Content, mayShowKeptLines: Bool) {
        var sides: [[Line]] = []
        for side in [old, new] {
            switch side {
            case .absent:
                sides.append([])
            case .oversized:
                return (.tooLarge, false)
            case .bytes(let data):
                guard data.count <= limits.fileBytes else { return (.tooLarge, false) }
                guard !data.contains(0), let text = String(validating: data, as: UTF8.self) else { return (.notText, false) }
                guard !holdsPrivateKey(text) else { return (.withheld, false) }
                let split = lines(of: [UInt8](data))
                guard split.count <= limits.fileLines else { return (.tooLarge, false) }
                sides.append(split)
            }
        }
        guard budget.output > 0 else { return (.lines([], isCut: true), false) }
        return shown(sides[0], sides[1], limits: limits, budget: &budget)
    }

    private static func lines(of bytes: [UInt8]) -> [Line] {
        var lines = bytes.split(separator: 0x0A, omittingEmptySubsequences: false).map {
            Line(bytes: $0, isTerminated: true)
        }
        // What follows the last newline is a line only when it holds something.
        if let last = lines.popLast(), !last.bytes.isEmpty {
            lines.append(Line(bytes: last.bytes, isTerminated: false))
        }
        return lines
    }

    private static func shown(
        _ old: [Line],
        _ new: [Line],
        limits: Limits,
        budget: inout Budget
    ) -> (content: AIToolsFileText.Content, mayShowKeptLines: Bool) {
        var numbers: [Line: Int] = [:]
        func number(_ line: Line) -> Int {
            if let number = numbers[line] { return number }
            numbers[line] = numbers.count
            return numbers.count - 1
        }
        let oldNumbers = old.map(number)
        let newNumbers = new.map(number)

        var head = 0
        while head < min(old.count, new.count), oldNumbers[head] == newNumbers[head] { head += 1 }
        var tail = 0
        while tail < min(old.count, new.count) - head,
              oldNumbers[old.count - 1 - tail] == newNumbers[new.count - 1 - tail] { tail += 1 }
        let oldMiddle = head..<old.count - tail
        let newMiddle = head..<new.count - tail

        // Without a search result the whole middle counts as replaced, which is true if not minimal.
        let found = edits(
            from: Array(oldNumbers[oldMiddle]), to: Array(newNumbers[newMiddle]), limit: limits.edits, steps: &budget.steps
        )
        let middle = found?.map { edit -> Edit in
            switch edit {
            case .same(let index): .same(old: index + head)
            case .removed(let index): .removed(old: index + head)
            case .added(let index): .added(new: index + head)
            }
        } ?? oldMiddle.map { .removed(old: $0) } + newMiddle.map { .added(new: $0) }
        let all = (0..<head).map { .same(old: $0) } + middle + (old.count - tail..<old.count).map { .same(old: $0) }
        let mayShowKeptLines = found == nil && !Set(oldNumbers[oldMiddle]).isDisjoint(with: newNumbers[newMiddle])
        return (rendered(all, old: old, new: new, limits: limits, budget: &budget), mayShowKeptLines)
    }

    private static func rendered(
        _ edits: [Edit],
        old: [Line],
        new: [Line],
        limits: Limits,
        budget: inout Budget
    ) -> AIToolsFileText.Content {
        var isNear = [Bool](repeating: false, count: edits.count)
        var reach = 0
        for index in edits.indices {
            if case .same = edits[index] {
                if reach > 0 { isNear[index] = true }
                reach -= 1
            } else {
                for before in max(0, index - limits.context)...index { isNear[before] = true }
                reach = limits.context
            }
        }

        let marks = Marks(old, new)
        let differences = differences(in: edits, old: old, new: new, limits: limits)
        // A long replacement must not push the new lines out of sight behind the old ones.
        let longestRun = max(1, limits.shownLines / 2)
        var lines: [AIToolsTextLine] = []
        var isCut = false
        var isAfterGap = false
        var run = (kind: AIToolsTextLine.Kind.same, length: 0)
        for (index, edit) in edits.enumerated() {
            guard isNear[index] else {
                isAfterGap = !lines.isEmpty
                continue
            }
            let kind: AIToolsTextLine.Kind
            let line: Line
            switch edit {
            case .same(let position): (kind, line) = (.same, old[position])
            case .removed(let position): (kind, line) = (.removed, old[position])
            case .added(let position): (kind, line) = (.added, new[position])
            }
            run = (kind, kind == run.kind ? run.length + 1 : 1)
            if kind != .same, run.length > longestRun {
                isCut = true
                continue
            }
            guard lines.count + (isAfterGap ? 1 : 0) < limits.shownLines, budget.output > 0 else {
                isCut = true
                break
            }
            let shown = shownLine(kind, line, difference: differences[index] ?? 0, marks: marks, limit: limits.lineBytes)
            guard shown.text.utf8.count < budget.output else {
                budget.output = 0
                isCut = true
                break
            }
            if isAfterGap {
                lines.append(AIToolsTextLine(.gap, ""))
                isAfterGap = false
            }
            budget.output -= shown.text.utf8.count + 1
            lines.append(shown)
        }
        return .lines(lines, isCut: isCut)
    }

    /// Where each changed line that is too long to be shown whole first differs from the line of the
    /// other side it is most like, by its place in `edits`.
    private static func differences(in edits: [Edit], old: [Line], new: [Line], limits: Limits) -> [Int: Int] {
        var found: [Int: Int] = [:]
        var steps = limits.lineSteps
        for block in edits.indices.split(whereSeparator: { if case .same = edits[$0] { true } else { false } }) {
            var removed: [(index: Int, bytes: ArraySlice<UInt8>)] = []
            var added: [(index: Int, bytes: ArraySlice<UInt8>)] = []
            for index in block {
                switch edits[index] {
                case .same: break
                case .removed(let position): removed.append((index, old[position].bytes))
                case .added(let position): added.append((index, new[position].bytes))
                }
            }
            for (lines, others) in [(removed, added), (added, removed)] {
                for line in lines where line.bytes.count > limits.lineBytes {
                    for other in others {
                        guard steps > 0 else { return found }
                        let alike = zip(line.bytes, other.bytes).prefix(steps).prefix { $0 == $1 }.count
                        steps -= alike + 1
                        found[line.index] = max(found[line.index] ?? 0, alike)
                    }
                }
            }
        }
        return found
    }

    private static func shownLine(
        _ kind: AIToolsTextLine.Kind, _ line: Line, difference: Int, marks: Marks, limit: Int
    ) -> AIToolsTextLine {
        let endsWithReturn = line.isTerminated && line.bytes.last == 0x0D
        let bytes = endsWithReturn ? line.bytes.dropLast() : line.bytes
        var shownMarks: Set<AIToolsTextLine.Mark> = []
        var start = bytes.startIndex
        if bytes.count > limit, difference > limit / 2 {
            start += min(difference, bytes.count) - max(1, limit / 4)
            // Not inside a character.
            while bytes[start] & 0xC0 == 0x80 { start -= 1 }
            shownMarks.insert(.cut)
        }

        var text: [UInt8] = []
        for piece in pieces(of: bytes) where piece.bytes.endIndex > start {
            guard text.count <= limit else { break }
            // A key is looked for in the whole word: a part of one no longer has its shape.
            if piece.isWord, let masked = masked(String(decoding: piece.bytes, as: UTF8.self)) {
                text += masked.utf8
                shownMarks.insert(.masked)
            } else {
                text += piece.bytes[max(start, piece.bytes.startIndex)...]
            }
        }
        var end = text.count
        if end > limit {
            end = limit
            while end > 0, text[end] & 0xC0 == 0x80 { end -= 1 }
        }
        var shown = (start > bytes.startIndex ? "…" : "") + String(decoding: text[..<end], as: UTF8.self)
        if end < text.count {
            shown += "…"
            shownMarks.insert(.cut)
        }
        if endsWithReturn, marks.carriageReturn {
            shown += "␍"
            shownMarks.insert(.carriageReturn)
        }
        if !line.isTerminated, marks.missingNewline {
            shown += "⊘"
            shownMarks.insert(.missingNewline)
        }
        return AIToolsTextLine(kind, shown, marks: shownMarks)
    }

    /// The shortest edits from `old` to `new` (Myers), or `nil` when they are more than `limit` or
    /// the search would take more than `steps`. Time and memory are bounded by `limit`, never by the
    /// product of both lengths.
    static func edits(from old: [Int], to new: [Int], limit: Int, steps: inout Int) -> [Edit]? {
        let most = min(old.count + new.count, limit)
        guard abs(old.count - new.count) <= most else { return nil }
        // `furthest[k + offset]`: how far into `old` a path on diagonal `k` has come.
        let offset = most + 1
        var furthest = [Int](repeating: 0, count: 2 * most + 3)
        var trace: [[Int]] = []
        for distance in 0...most {
            guard !Task.isCancelled else { return nil }
            for diagonal in stride(from: -distance, through: distance, by: 2) {
                let isInsertion = diagonal == -distance
                    || (diagonal != distance && furthest[diagonal - 1 + offset] < furthest[diagonal + 1 + offset])
                let start = isInsertion ? furthest[diagonal + 1 + offset] : furthest[diagonal - 1 + offset] + 1
                var x = start
                while x < old.count, x - diagonal < new.count, old[x] == new[x - diagonal] { x += 1 }
                furthest[diagonal + offset] = x
                steps -= min(steps, 1 + x - start)
                if x >= old.count, x - diagonal >= new.count {
                    return path(through: trace, old: old.count, new: new.count)
                }
                if steps == 0 { return nil }
            }
            trace.append(Array(furthest[(offset - distance)...(offset + distance)]))
        }
        return nil
    }

    /// Walks the search back from the end; `trace[d]` holds the diagonals `-d...d` after `d` edits.
    private static func path(through trace: [[Int]], old: Int, new: Int) -> [Edit] {
        var edits: [Edit] = []
        var x = old
        var y = new
        for distance in trace.indices.reversed() {
            let furthest = trace[distance]
            let diagonal = x - y
            func reached(_ other: Int) -> Int { furthest[other + distance] }
            // The diagonals `distance + 1` edits could have come from.
            let isInsertion = diagonal - 1 < -distance
                || (diagonal + 1 <= distance && reached(diagonal - 1) < reached(diagonal + 1))
            let previous = isInsertion ? diagonal + 1 : diagonal - 1
            let previousX = reached(previous)
            let previousY = previousX - previous
            let afterX = isInsertion ? previousX : previousX + 1
            while x > afterX {
                x -= 1
                y -= 1
                edits.append(.same(old: x))
            }
            edits.append(isInsertion ? .added(new: previousY) : .removed(old: previousX))
            x = previousX
            y = previousY
        }
        while x > 0 {
            x -= 1
            edits.append(.same(old: x))
        }
        return edits.reversed()
    }
}
