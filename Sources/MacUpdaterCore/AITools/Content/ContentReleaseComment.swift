/// Tells whether a line of Markdown leaves an HTML comment open. Marks inside inline code do not count.
enum ContentReleaseComment {
    private static let tick = UInt8(ascii: "`")

    /// Reads every byte a fixed number of times at most: the line comes from other people.
    static func staysOpen<Line: RandomAccessCollection>(after line: Line) -> Bool
    where Line.Element == UInt8, Line.Index == Int {
        let codeEnds = codeEnds(in: line)
        var isOpen = false
        var index = line.startIndex
        while index < line.endIndex {
            if isOpen {
                let isEnd = line[index...].starts(with: "-->".utf8)
                isOpen = !isEnd
                index += isEnd ? 3 : 1
            } else if let end = codeEnds[index] {
                index = end
            } else {
                isOpen = line[index...].starts(with: "<!--".utf8)
                index += isOpen ? 4 : 1
            }
        }
        return isOpen
    }

    /// Where to go on from the start of each run of ticks: behind the next run of the same length, which
    /// closes the code, or behind the run itself when none does.
    private static func codeEnds<Line: RandomAccessCollection>(in line: Line) -> [Int: Int]
    where Line.Element == UInt8, Line.Index == Int {
        var runs: [Range<Int>] = []
        var start: Int?
        for (index, byte) in zip(line.indices, line) {
            if byte == tick {
                start = start ?? index
            } else if let first = start {
                runs.append(first..<index)
                start = nil
            }
        }
        if let first = start { runs.append(first..<line.endIndex) }

        var ends: [Int: Int] = [:]
        var nextEnds: [Int: Int] = [:]
        for run in runs.reversed() {
            ends[run.lowerBound] = nextEnds[run.count] ?? run.upperBound
            nextEnds[run.count] = run.upperBound
        }
        return ends
    }
}
