import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("The lines and the limits of an Ollama download")
struct OllamaPullWatchTests {

    private func watch(_ expected: [OllamaTransferCost.Layer] = []) -> OllamaPullWatch {
        OllamaPullWatch(expected: expected, startedAt: .zero)
    }

    private func layer(_ digest: String, total: Int64? = nil, completed: Int64? = nil) -> Data {
        let fields = [
            #""status":"pulling x""#, #""digest":"\#(digest)""#,
            total.map { #""total":\#($0)"# }, completed.map { #""completed":\#($0)"# },
        ]
        return Data("{\(fields.compactMap { $0 }.joined(separator: ","))}".utf8)
    }

    private func status(_ text: String) -> Data {
        Data(#"{"status":"\#(text)"}"#.utf8)
    }

    @Test func aRecordedFirstDownloadIsFollowedToItsSuccess() {
        var watch = watch()

        let steps = OllamaPullLines.firstDownload.map { watch.read(Data($0.utf8), at: .seconds(1)) }

        #expect(steps == [
            .goesOn(nil),
            .goesOn(.init(completedBytes: 0, totalBytes: 45_949_216)),
            .goesOn(.init(completedBytes: 458_752, totalBytes: 45_949_216)),
            .goesOn(.init(completedBytes: 41_533_422, totalBytes: 45_949_216)),
            .goesOn(.init(completedBytes: 41_533_422, totalBytes: 45_960_573)),
            .goesOn(.init(completedBytes: 41_533_422, totalBytes: 45_960_589)),
            .goesOn(.init(completedBytes: 41_533_829, totalBytes: 45_960_996)),
            .goesOn(.init(completedBytes: 45_960_996, totalBytes: 45_960_996)),
            .goesOn(nil), .ended(.done),
        ])
    }

    @Test func theTotalOfAKnownManifestHoldsFromTheFirstLine() {
        var watch = watch([.init(digest: "a", bytes: 100), .init(digest: "b", bytes: 20)])

        #expect(watch.read(layer("a", total: 100, completed: 30), at: .zero)
            == .goesOn(.init(completedBytes: 30, totalBytes: 120)))
    }

    @Test func theTotalIsUnknownUntilEveryLayerHasOne() {
        var watch = watch([.init(digest: "a", bytes: 100), .init(digest: "b", bytes: nil)])

        #expect(watch.read(layer("a", total: 100, completed: 30), at: .zero)
            == .goesOn(.init(completedBytes: 30, totalBytes: nil)))
        #expect(watch.read(layer("b", total: 20), at: .zero)
            == .goesOn(.init(completedBytes: 30, totalBytes: 120)))
    }

    @Test func progressFallsWithTheServerAndARepeatedLineIsNoNews() {
        var watch = watch()
        _ = watch.read(layer("a", total: 100, completed: 80), at: .zero)

        #expect(watch.read(layer("a", total: 100, completed: 80), at: .zero) == .goesOn(nil))
        #expect(watch.read(layer("a", total: 100, completed: 40), at: .zero)
            == .goesOn(.init(completedBytes: 40, totalBytes: 100)))
        #expect(watch.read(layer("a", total: 100), at: .zero)
            == .goesOn(.init(completedBytes: 0, totalBytes: 100)))
    }

    /// The server sends no last line for a layer, so the lines alone end short of the total.
    @Test func verifyingCompletesOnlyTheLayersTheServerNamed() {
        var watch = watch([.init(digest: "a", bytes: 100), .init(digest: "b", bytes: 20)])
        _ = watch.read(layer("a", total: 100, completed: 95), at: .zero)

        #expect(watch.read(status("verifying sha256 digest"), at: .zero)
            == .goesOn(.init(completedBytes: 100, totalBytes: 120)))
    }

    @Test(arguments: [
        (OllamaPullLines.signedError, AIToolsChangeCommandEnd.failed),
        (#"{"status":"success","error":{"code":1}}"#, .failed),
        ("<html>", .unexpectedAnswer),
        ("[]", .unexpectedAnswer),
    ])
    func aLineThatEndsTheDownload(line: String, end: AIToolsChangeCommandEnd) {
        var watch = watch()

        #expect(watch.read(Data(line.utf8), at: .zero) == .ended(end))
    }

    /// An error can hold a signed address, so its text goes nowhere from here.
    @Test func theTextOfAnErrorIsNotKept() {
        var watch = watch()

        let step = watch.read(Data(OllamaPullLines.signedError.utf8), at: .zero)

        #expect(OllamaPullLines.signedError.contains("SECRET-MARK"))
        #expect(!String(reflecting: (watch, step)).contains("SECRET-MARK"))
    }

    @Test func anUnknownStatusIsIgnored() {
        var watch = watch()

        #expect(watch.read(status("polishing"), at: .zero) == .goesOn(nil))
        #expect(watch.read(Data(#"{"note":1}"#.utf8), at: .zero) == .goesOn(nil))
    }

    // MARK: - Limits

    @Test func silenceIsAllowedForTwoMinutesAfterEachLine() {
        var watch = watch()
        #expect(watch.deadline == .seconds(120))

        _ = watch.read(status("pulling manifest"), at: .seconds(100))

        #expect(watch.deadline == .seconds(220))
    }

    @Test func repeatedLinesDoNotProlongAStandstillPastFiveMinutes() {
        var watch = watch()
        _ = watch.read(layer("a", total: 100, completed: 50), at: .seconds(10))
        for second in stride(from: 20, through: 300, by: 10) {
            _ = watch.read(layer("a", total: 100, completed: 50), at: .seconds(second))
        }
        #expect(watch.deadline == .seconds(310))

        _ = watch.read(layer("a", total: 100, completed: 20), at: .seconds(305))

        #expect(watch.deadline == .seconds(425))
    }

    @Test(arguments: [(5_000_000_000, 120), (6_000_000_000, 120), (40_000_000_000, 800)] as [(Int64, Int)])
    func verifyingMayBeSilentAsLongAsTheLayersNeed(bytes: Int64, seconds: Int) {
        var watch = watch()
        _ = watch.read(layer("a", total: bytes, completed: bytes), at: .seconds(1_000))

        _ = watch.read(status("verifying sha256 digest"), at: .seconds(1_000))
        #expect(watch.deadline == .seconds(1_000 + seconds))

        _ = watch.read(status("writing manifest"), at: .seconds(1_010))
        #expect(watch.deadline == .seconds(1_130))
    }
}

/// Lines recorded from Ollama 0.40.26. The signed address of the error is made up.
enum OllamaPullLines {
    static let modelLayer = "sha256:797b70c4edf85907fe0a49eb85811256f65fa0f7bf52166b147fd16be2be4662"

    static let firstDownload = [
        #"{"status":"pulling manifest"}"#,
        #"{"status":"pulling 797b70c4edf8","digest":"\#(modelLayer)","total":45949216}"#,
        #"{"status":"pulling 797b70c4edf8","digest":"\#(modelLayer)","total":45949216,"completed":458752}"#,
        #"{"status":"pulling 797b70c4edf8","digest":"\#(modelLayer)","total":45949216,"completed":41533422}"#,
        #"{"status":"pulling c71d239df917","digest":"sha256:c71d239df91726fc519c6eb72d318ec65820627232b2f796219e87dcf35d0ab4","total":11357}"#,
        #"{"status":"pulling 85011998c600","digest":"sha256:85011998c600549934d2b696d7f0cb5078192b56f6c954f6987bf9228870017e","total":16}"#,
        #"{"status":"pulling 548455b72658","digest":"sha256:548455b7265836afeea130cfc8919fa3311af2a55b9fec3cbd04e811bb600ee8","total":407,"completed":407}"#,
        #"{"status":"verifying sha256 digest"}"#,
        #"{"status":"writing manifest"}"#,
        #"{"status":"success"}"#,
    ]

    static let signedError = #"{"error":"max retries exceeded: Get \"https://storage.invalid/data?X-Amz-Signature=SECRET-MARK\": connection refused"}"#
}
