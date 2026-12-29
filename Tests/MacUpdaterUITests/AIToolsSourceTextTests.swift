import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("The words and actions the AI Tools sources share") @MainActor
struct AIToolsSourceTextTests {
    @Test func anUpdateIsCalledMissingOnlyAfterACompleteCheck() async {
        let complete = Self.scan()
        #expect(AIToolsUpdateRow(key: "f:example-agent", in: complete) == .notChecked)
        await complete.runCheck()
        #expect(AIToolsUpdateRow(key: "f:example-agent", in: complete) == .shown)
        #expect(AIToolsUpdateRow(key: "m:/Applications/Example Editor.app", in: complete) == .shown)
        #expect(AIToolsUpdateRow(key: "n:example-agent", in: complete) == .none, "another way of installing")
        #expect(AIToolsUpdateRow(key: "f:example-agent", in: complete).reason == nil)

        let incomplete = Self.scan(failedChecks: 1)
        await incomplete.runCheck()
        #expect(AIToolsUpdateRow(key: "n:example-agent", in: incomplete) == .incompleteCheck)

        withLanguage(.pl) {
            #expect(AIToolsUpdateRow.none.reason == "Nie ma teraz czekającej aktualizacji.")
        }
    }

    @Test func onlyAWebPageGetsAButton() throws {
        for address in ["https://example.com/tool", "http://example.com"] {
            #expect(AIToolsSourceText.buttonTitle(.openPage(try #require(URL(string: address)))) != nil, "\(address)")
        }
        for address in ["file:///Applications/Example.app", "example-editor://install/thing", "javascript:alert(1)"] {
            #expect(AIToolsSourceText.buttonTitle(.openPage(try #require(URL(string: address)))) == nil, "\(address)")
        }
    }

    @Test func theSettingsSentenceSaysWhenTheOtherToolsAreRead() {
        let added = "Pozostałe narzędzia AI czytam dopiero wtedy, gdy otworzysz ich stronę."
        withLanguage(.pl) {
            for (isFound, hasProviders, isAdded) in [(true, true, true), (true, false, false), (false, true, false)] {
                let mac = AIToolsSourcesFixture(probe: .nothing, isOtherToolFound: isFound, hasProviders: hasProviders)
                defer { mac.tearDown() }
                let sentence = AIToolsSettingsCard.sentence(for: mac.wega.store, sources: mac.store)
                #expect(sentence.hasPrefix("Nie znalazłam Claude Code na tym Macu."))
                #expect(sentence.hasSuffix(added) == isAdded, "found: \(isFound), pages: \(hasProviders)")
            }
        }
    }

    private static func scan(failedChecks: Int = 0) -> ScanStore {
        let runner = ScanStoreRuntimeProcessRunner { request in
            let stdout = request.arguments.starts(with: ["outdated", "--json=v2"])
                ? #"{"formulae":[{"name":"example-agent","installed_versions":["1.0"],"current_version":"2.0"}],"casks":[]}"#
                : ""
            return ProcessResult(exitCode: 0, stdout: stdout, stderr: "")
        }
        let editor = ManualOutdatedApp(
            name: "Example Editor", path: URL(fileURLWithPath: "/Applications/Example Editor.app"),
            installedVersion: "1.0", availableVersion: "2.0", source: .sparkle)
        return makeScanStoreRuntimeHarness(runner: runner, manualScan: { _, _ in ([editor], failedChecks) }).store
    }
}
