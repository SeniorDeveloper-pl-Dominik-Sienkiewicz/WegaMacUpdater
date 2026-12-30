import Testing
@testable import MacUpdaterCore

@Suite("An open comment in a line of a changelog")
struct ContentReleaseCommentTests {
    @Test func marksInInlineCodeDoNotCount() {
        let open = ["<!--", "a <!-- b --> <!-- c", "` <!--", "`` a ` <!--", "`a` <!-- `-->` is an end --> <!--"]
        let closed = ["", "<!-- a -->", "`<!--`", "`` ` <!-- ``", "a `<!--` b ``<!--``", "<!-- ` --> `<!--`", "-->"]

        for line in open { #expect(ContentReleaseComment.staysOpen(after: Array(line.utf8)), "\(line)") }
        for line in closed { #expect(!ContentReleaseComment.staysOpen(after: Array(line.utf8)), "\(line)") }
    }

    @Test func theWorkGrowsWithTheLengthOfTheLineOnly() {
        let runs = (1...300).map { String(repeating: "`", count: $0) }.joined(separator: " ")
        let lines = [runs, runs + " <!--", String(repeating: "<!-- ` ", count: 5_000), String(repeating: "` `` ", count: 5_000)]

        for line in lines {
            let counted = CountedBytes(line)
            _ = ContentReleaseComment.staysOpen(after: counted)
            #expect(counted.reads.count <= 10 * counted.count, "\(line.prefix(12))")
        }
    }
}

private struct CountedBytes: RandomAccessCollection {
    final class Reads { var count = 0 }

    let reads = Reads()
    private let bytes: [UInt8]

    init(_ text: String) { bytes = Array(text.utf8) }

    var startIndex: Int { 0 }
    var endIndex: Int { bytes.count }

    subscript(index: Int) -> UInt8 {
        reads.count += 1
        return bytes[index]
    }
}
