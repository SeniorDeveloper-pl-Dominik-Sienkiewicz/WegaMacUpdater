import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Source participation")
struct InactiveSourceTests {
    @Test func aReportWithOnlyMissingToolsDoesNotRestoreTheDefaultSourceList() {
        let missing = ScanSourceReport(outcome: .notInstalled)
        let reports = ScanSourceReports(brew: missing, mas: missing, npm: missing)
        #expect(UpdateBandPresentation.SourceChip.chips(from: reports).isEmpty)
    }

    @Test func failureAbsenceAndMissingEvidenceAreNamedSeparately() {
        let reports = ScanSourceReports(brew: .init(outcome: .failed("brew")), mas: .init(outcome: .succeeded),
                                        npm: .init(outcome: .notInstalled))
        let notes = SourceCommunication.coverageNotes(reports)
        #expect(notes.count == 3)
        #expect(notes.first?.contains("Homebrew") == true)
        #expect(notes.dropFirst().first?.contains("npm") == true)
        #expect(notes.last?.contains(SourceCommunication.readyName(.manual)) == true)
        #expect(!notes.contains { $0.contains("Mac App Store") })
    }
}
