import Foundation
import Testing
import MacUpdaterCore

@Suite("Evidence behind source status")
struct SourceStatusTests {
    @Test(arguments: [
        (ScanSourceReport?.none, 0, SourceStatus.unknown),
        (ScanSourceReport(outcome: .notInstalled), 0, .missingTool),
        (ScanSourceReport(outcome: .failed("npm")), 0, .failed),
        (ScanSourceReport(outcome: .failed("mas")), 3, .failed),
        (ScanSourceReport(outcome: .succeeded), 0, .answered(0)),
        (ScanSourceReport(outcome: .succeeded), 2, .answered(2)),
    ])
    func onlySuccessfulChecksCanReportAnEmptyList(report: ScanSourceReport?, count: Int, expected: SourceStatus) {
        #expect(SourceStatus.list(report, count: count) == expected)
    }

    @Test func newerWindowReportsTakePriorityOverOlderAgentLists() {
        let agent = Date(timeIntervalSinceReferenceDate: 100)
        #expect(!SourceStatus.prefersPublishedResult(agent, over: agent.addingTimeInterval(1)))
        #expect(SourceStatus.prefersPublishedResult(agent, over: agent))
        #expect(SourceStatus.prefersPublishedResult(agent, over: nil))
        #expect(!SourceStatus.prefersPublishedResult(nil, over: agent))
    }

    @Test func blockedScanWithoutSourceReportsStillNeedsAttention() {
        let empty = ScanSourceReports()
        #expect(SourceStatus.needsAttention(empty, scanComplete: false))
        #expect(!SourceStatus.needsAttention(empty, scanComplete: true))
        let failure = ScanSourceReports(mas: .init(outcome: .failed("mas")))
        #expect(SourceStatus.needsAttention(failure, scanComplete: true))
    }

    @Test func missingPayloadCannotCertifyAnEmptyBrewList() {
        #expect(SourceStatus.list(.init(outcome: .succeeded), count: nil) == .unknown)
    }

    @Test func lightweightQuerySkipsMetadataButMissingHistoryDoesNotProveItWasSkipped() {
        #expect(SourceStatus.catalog(in: .init(brew: .init(outcome: .succeeded))) == .skipped)
        #expect(SourceStatus.catalog(in: .init()) == .unknown)
        let stale = ScanSourceReports(brewMetadata: .init(outcome: .failed("brew update")), brew: .init(outcome: .succeeded))
        #expect(SourceStatus.catalog(in: stale) == .failed)
    }
}
