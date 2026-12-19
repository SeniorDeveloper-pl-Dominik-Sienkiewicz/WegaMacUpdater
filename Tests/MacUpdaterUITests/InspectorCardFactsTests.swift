import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Inspector card evidence")
struct InspectorCardFactsTests {
    @Test func protectionDistinguishesCheckingPlannedAndUnavailable() {
        #expect(InspectorCardFacts.backup(token: "editor", verdicts: [:], resolved: []) == .checking)
        #expect(InspectorCardFacts.backup(token: "editor", verdicts: ["editor": .protected], resolved: ["editor"]) == .planned)
        #expect(InspectorCardFacts.backup(token: "editor", verdicts: [:], resolved: ["editor"]) == .unavailable)
        #expect(InspectorCardFacts.backup(token: "editor", verdicts: ["editor": .unprotected(.noAppBundle)], resolved: ["editor"]) == .unavailable)
        #expect(InspectorCardFacts.backup(token: nil, verdicts: [:], resolved: []) == .unavailable)
    }

    @Test func notesIdentityIncludesInstallationAndVersion() {
        let path = URL(fileURLWithPath: "/Preview/A/Editor.app")
        let sameName = URL(fileURLWithPath: "/Preview/B/Editor.app")
        func update(_ path: URL, version: String) -> InspectedUpdate {
            .manual(.init(name: "Editor", path: path, installedVersion: "1", availableVersion: version, source: .sparkle))
        }
        let first = InspectorCardFacts.notesIdentity(update(path, version: "2"))
        #expect(first != InspectorCardFacts.notesIdentity(update(path, version: "3")))
        #expect(first != InspectorCardFacts.notesIdentity(update(sameName, version: "2")))
    }

    @Test func externalNotesLinkRequiresHTTPSHostAndNoCredentials() {
        #expect(InspectorCardFacts.publisherLink(URL(string: "https://example.com/notes")) != nil)
        for link in ["http://example.com/notes", "file:///tmp/notes", "https:/notes", "https://user:pass@example.com/"] {
            #expect(InspectorCardFacts.publisherLink(URL(string: link)) == nil)
        }
    }

    @Test func rulesUseTheInstallationAndItsVerifiedAlias() {
        let item = ManualOutdatedApp(name: "Editor", path: URL(fileURLWithPath: "/Preview/Editor.app"),
                                      installedVersion: "1", availableVersion: "2", source: .sparkle, caskPolicyToken: "editor")
        let rules: [String: UpdatePolicy] = [item.policyKey: .pinned(version: "2"), "c:editor": .skipped(version: "3"), "manual:other": .ignored]
        #expect(InspectorCardFacts.applicableRules(.manual(item), rules: rules) == [.pinned(version: "2"), .skipped(version: "3")])
    }
}

@MainActor
@Suite("Inspector release note cancellation")
struct InspectorNotesCancellationTests {
    @Test func aCancelledRequestCannotReplaceANewInstallationsNotes() async {
        let first = URL(string: "https://example.com/first")!
        let second = URL(string: "https://example.com/second")!
        var oldResponse: CheckedContinuation<ReleaseNotesLinkFetcher.Outcome, Never>?
        let (started, signal) = AsyncStream<Void>.makeStream()
        let old = ReleaseNotesLoader { _ in
            await withCheckedContinuation { continuation in
                oldResponse = continuation
                signal.yield(())
                signal.finish()
            }
        }
        let current = ReleaseNotesLoader { _ in .notes(text: "Current", truncated: false) }
        let task = Task { await old.loadIfNeeded(from: first) }
        for await _ in started { break }
        #expect(old.state == .loading)

        task.cancel()
        await current.loadIfNeeded(from: second)
        oldResponse?.resume(returning: .notes(text: "Late", truncated: false))
        await task.value

        #expect(old.state == .idle)
        #expect(current.state == .loaded(text: "Current", truncated: false))
    }
}
