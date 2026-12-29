import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport

@Suite("Saved Claude Code check result")
struct AIToolsSavedResultTests {

    @Test func resultSurvivesSavingAndReading() throws {
        let fixture = try ClaudeProfileFixture("saved-result-round-trip")
        defer { fixture.tearDown() }
        let result = try sampleResult()

        AIToolsSavedResult(io: savedFile(in: fixture)).save(result)

        #expect(AIToolsSavedResult(io: savedFile(in: fixture)).load() == result)
    }

    @Test func savingNothingLeavesAReadableFileWithNothingInIt() throws {
        let fixture = try ClaudeProfileFixture("saved-result-empty")
        defer { fixture.tearDown() }
        let io = savedFile(in: fixture)

        AIToolsSavedResult(io: io).save(try sampleResult())
        AIToolsSavedResult(io: io).save(nil)

        let data = try #require(try io.read())
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["schemaVersion"] as? Int == 1)
        #expect(object["result"] == nil)
        #expect(AIToolsSavedResult(io: io).load() == nil)
    }

    @Test func missingDamagedAndOtherSchemaFilesGiveNoResultAndNoError() throws {
        let fixture = try ClaudeProfileFixture("saved-result-unreadable")
        defer { fixture.tearDown() }
        let io = savedFile(in: fixture)
        #expect(AIToolsSavedResult(io: io).load() == nil)

        let unreadable = [
            "{\"schemaVersion\":1,\"result\":",
            "not json at all",
            "{\"schemaVersion\":2,\"result\":null}",
            "{\"schemaVersion\":2,\"result\":{\"future\":true}}",
        ]
        for text in unreadable {
            try fixture.write(text, to: "WegaMacUpdater/ai-tools-last-check.json")
            #expect(AIToolsSavedResult(io: io).load() == nil, "\(text)")
        }

        AIToolsSavedResult(io: io).save(try sampleResult())
        let current = try #require(try io.read())
        let otherVersion = try #require(
            String(data: current, encoding: .utf8)?.replacingOccurrences(
                of: "\"schemaVersion\":1", with: "\"schemaVersion\":2"
            )
        )
        #expect(otherVersion.contains("\"schemaVersion\":2"))
        try fixture.write(otherVersion, to: "WegaMacUpdater/ai-tools-last-check.json")
        #expect(AIToolsSavedResult(io: io).load() == nil, "a complete result stamped with schema 2")
    }

    @Test func theSavedTextHoldsNoInstallFolderProjectPathOrUserAddress() throws {
        let fixture = try ClaudeProfileFixture("saved-result-no-path")
        defer { fixture.tearDown() }
        let io = savedFile(in: fixture)

        AIToolsSavedResult(io: io).save(try sampleResult())

        let data = try #require(try io.read())
        // JSONEncoder writes "/" as "\/"; the checks read the text as its values, unescaped.
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
        #expect(!text.contains(fixture.home.path))
        #expect(!text.contains(NSHomeDirectory()))
        #expect(!text.contains("\"/"), "no string value is an absolute path")
        #expect(!text.contains("/Users/"))
        #expect(!text.contains("file:"))
        #expect(!text.contains("~"))
        #expect(!text.contains(".claude"))
    }

    @Test func aFailedSaveThrowsNothingAndIsReportedOnce() throws {
        let lines = LineRecorder()
        let store = AIToolsSavedResult(io: FailingScanIO(), report: { lines.add($0) })

        store.save(try sampleResult())

        let expected = AIToolsSavedResult.failureLine(for: SavedResultWriteError.denied)
        #expect(lines.values == [expected])
        #expect(!expected.contains("/"))
    }

    @Test func anAppScanSavedInThePresentFormatStillOpensBesideThePluginFile() throws {
        let fixture = try ClaudeProfileFixture("saved-result-app-scan")
        defer { fixture.tearDown() }
        let scanFile = fixture.home.appendingPathComponent("WegaMacUpdater/last-scan.json")
        let scanIO = FileScanSnapshotIO(fileURL: scanFile)
        let snapshot = ScanSnapshot(
            scannedAt: Date(timeIntervalSince1970: 1_798_539_000),
            brew: nil,
            mas: [],
            npm: [],
            manual: []
        )
        let result = try sampleResult()
        try ScanResultStore(io: scanIO).save(snapshot)

        let pluginFile = AIToolsSavedResult.fileURL(beside: scanFile)
        AIToolsSavedResult(io: FileScanSnapshotIO(fileURL: pluginFile)).save(result)

        #expect(pluginFile.deletingLastPathComponent() == scanFile.deletingLastPathComponent())
        #expect(ScanResultStore(io: scanIO).load() == snapshot)
        #expect(AIToolsSavedResult(io: FileScanSnapshotIO(fileURL: pluginFile)).load() == result)
    }

    // MARK: - helpers

    private func savedFile(in fixture: ClaudeProfileFixture) -> FileScanSnapshotIO {
        FileScanSnapshotIO(fileURL: fixture.home.appendingPathComponent("WegaMacUpdater/ai-tools-last-check.json"))
    }

    private func sampleResult() throws -> AIToolsCheckResult {
        let identity = try #require(AIToolsPluginIdentity(key: "formatter@sample-tools", scope: .user))
        let plugin = AIToolsPlugin(
            id: .plugin(identity),
            installedVersion: "1.9.0",
            installedRevision: nil,
            isEnabled: true,
            comparison: .equal,
            evidence: AIToolsEvidence(
                source: .pluginManifest,
                offered: .version("1.9.0"),
                catalogDate: Date(timeIntervalSince1970: 1_796_947_200),
                comparedBy: .version
            ),
            contents: AIToolsContents(skills: 2, agents: 1, hooks: 0)
        )
        let catalog = AIToolsCatalog(
            name: "sample-tools",
            source: "github.com/example/sample-tools",
            kind: .git,
            copiedAt: Date(timeIntervalSince1970: 1_796_947_200),
            autoUpdate: true,
            isReadable: true,
            refreshBlock: nil,
            isCopyGitClone: true
        )
        return AIToolsCheckResult(
            checkedAt: Date(timeIntervalSince1970: 1_798_539_240),
            plugins: [plugin],
            catalogs: [catalog],
            isCatalogListReadable: true,
            otherScopeCount: 0,
            otherScopesAreProjectsOnly: true
        )
    }
}

private enum SavedResultWriteError: Error {
    case denied
}

private struct FailingScanIO: ScanSnapshotIO {
    func read() throws -> Data? { nil }
    func write(_ data: Data) throws { throw SavedResultWriteError.denied }
}

private final class LineRecorder {
    private(set) var values: [String] = []

    func add(_ line: String) {
        values.append(line)
    }
}
