import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

/// The reader and the saved result together: what one real check keeps on disk.
@Suite("A read profile as it is saved")
struct AIToolsGapTests {
    @Test func aReadProfileIsReadBackWholeAndItsFileNamesNoFolderOfThisMac() async throws {
        let fixture = try ClaudeProfileFixture.standard("saved-read")
        defer { fixture.tearDown() }
        let reader = ClaudePluginReader(home: fixture.home) { _ in }
        let outcome = try await reader.check(commandFound: true, at: Date(timeIntervalSince1970: 1_798_539_240))
        guard case .result(let read) = outcome else {
            Issue.record("no result: \(outcome)")
            return
        }
        let file = AIToolsSavedResult.fileURL(beside: fixture.home.appendingPathComponent("support/last-scan.json"))
        let saved = AIToolsSavedResult(io: FileScanSnapshotIO(fileURL: file))

        saved.save(read)

        #expect(saved.load() == read)
        let text = try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "\\/", with: "/")
        #expect(text.contains("formatter"), "the file that was looked through is the saved one")
        // Install folders, a project's and a folder catalog's path, an entry's address and its text.
        for kept in [fixture.home.path, "/srv/example", "https://", "Kept inside the catalog"] {
            #expect(!text.contains(kept), "\(kept)")
        }
    }
}
