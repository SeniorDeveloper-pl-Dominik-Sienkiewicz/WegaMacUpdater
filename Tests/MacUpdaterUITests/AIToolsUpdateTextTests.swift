import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

/// What the user reads before and after an update: a wrong claim here would be a wrong consent or
/// a false success.
@Suite("AI tools update words")
struct AIToolsUpdateTextTests {
    private typealias Samples = AIToolsUpdateSamples

    @Test(arguments: [AppLanguage.pl, .en])
    func everyReasonHasItsOwnWords(_ language: AppLanguage) {
        withLanguage(language) {
            let refusals = AIToolsRefusal.allCases.map(AIToolsUpdateText.text)
            let blocks = ([
                .stopped, .alreadyRunning, .noCommand, .stateUnreadable, .needsConsent, .startNotSaved, .earlierChangeOpen,
            ] + AIToolsPlanDifference.allCases.map { .changed([$0]) }).map { (block: AIToolsExecutionBlock) in
                AIToolsUpdateRunText.text(block)
            }
            let holds = AIToolsQueueHold.allCases.map(AIToolsUpdateRunText.text)
            let all = refusals + blocks + holds
            #expect(Set(all).count == all.count)
        }
    }

    /// The admission gives these also when a check failed, so they may not claim a finding.
    @Test func aReasonThatMayMeanAFailedCheckOnlySaysWhatCannotBeConfirmed() {
        withLanguage(.pl) {
            for refusal in [AIToolsRefusal.sourceUnknown, .installUnknown] {
                #expect(AIToolsUpdateText.text(refusal).hasPrefix("Nie umiem potwierdzić"))
            }
        }
    }

    @Test func onlyAProvenUpdateLooksLikeSuccess() {
        let plan = Samples.plan()
        for outcome in AIToolsOperationOutcome.allCases {
            for command in AIToolsCommandEnd.allCases {
                let item = AIToolsQueueItem(plan: plan, state: .ended(.ended(outcome, command: command)))
                let isUpdated = outcome == .updated
                #expect((AIToolsUpdateRunText.badge(item.state).variant == .success) == isUpdated, "\(outcome), \(command)")
                #expect((AIToolsUpdateRunText.endTitle([item], wasStopped: false) == tr("Pluginy zaktualizowane")) == isUpdated,
                        "\(outcome), \(command)")
            }
        }
    }

    @Test func aCommandThatSucceededWithoutAChangeIsToldAsSuch() {
        withLanguage(.pl) {
            #expect(AIToolsUpdateRunText.text(.unchanged, .done, Samples.plan())
                == "Claude Code zgłosił, że się udało, ale wersja się nie zmieniła. Nadal masz 1.9.0.")
            #expect(AIToolsUpdateRunText.text(.updated, .failed, Samples.plan())
                == "Claude Code zgłosił błąd. Masz teraz 1.10.0.")
        }
    }

    @Test func aStoppedRunNamesWhatWasDoneAndWhatNeverStarted() {
        let items = [
            AIToolsQueueItem(plan: Samples.plan("a"), state: .ended(.ended(.updated, command: .done))),
            AIToolsQueueItem(plan: Samples.plan("b"), state: .ended(.ended(.unchanged, command: .stopped))),
            AIToolsQueueItem(plan: Samples.plan("c"), state: .ended(.notStarted(.stopped))),
            AIToolsQueueItem(plan: Samples.plan("d"), state: .held(.cancelled)),
        ]
        withLanguage(.pl) {
            #expect(AIToolsUpdateRunText.summary(items) == "Zaktualizowane: 1 · Do sprawdzenia: 1 · Nie zaczęte: 2")
            #expect(AIToolsUpdateRunText.endTitle(items, wasStopped: true) == "Aktualizacja pluginów zatrzymana")
        }
    }

    @Test func openSessionsAreMentionedOnlyAfterAChange() {
        func hint(_ outcome: AIToolsOperationOutcome) -> String? {
            AIToolsUpdateRunText.sessionHint([AIToolsQueueItem(plan: Samples.plan(), state: .ended(.ended(outcome, command: .done)))])
        }
        #expect(hint(.updated)?.contains("/reload-plugins") == true)
        #expect(hint(.otherTarget) != nil)
        #expect(hint(.unchanged) == nil)
    }

    @Test func newAndChangedHooksAndServersAreSeparateWarningsBeforeTheRest() {
        let changes = AIToolsContentChanges(changes: [
            .init(part: .script, kind: .added, name: "run.sh"),
            .init(part: .mcpServer, kind: .changed, name: "search"),
            .init(part: .hook, kind: .removed, name: "Stop"),
            .init(part: .hook, kind: .added, name: "PostToolUse"),
        ], isComplete: true)
        withLanguage(.pl) {
            let groups = AIToolsUpdateText.changeGroups(changes)
            #expect(groups.map(\.title) == [
                "Hooki: nowe", "Serwery MCP w pluginie: zmienione", "Hooki: usunięte", "Skrypty w pluginie: nowe",
            ])
            #expect(groups.map { $0.warning != nil } == [true, true, false, false])
        }
    }

    @Test func aWarningHidesNoNameTheUserAgreesTo() {
        let names = (1...20).map { "name-\($0)" }
        func group(_ part: AIToolsContentChange.Part) -> AIToolsUpdateChangeGroup? {
            AIToolsUpdateText.changeGroups(.init(changes: names.map { .init(part: part, kind: .added, name: $0) }, isComplete: true)).first
        }
        #expect(group(.hook)?.names == names)
        #expect(group(.script)?.names.count == AIToolsUpdateText.listLimit)
        #expect(group(.script)?.hidden == names.count - AIToolsUpdateText.listLimit)
    }

    @Test func aNameOfAnotherProgramStaysOnOneShortLineWithoutInvisibleCharacters() {
        #expect(AIToolsUpdateText.plain("a\nb\u{202E}c\u{200B}") == "a\u{FFFD}b\u{FFFD}c\u{FFFD}")
        #expect(AIToolsUpdateText.plain("**bold** <b>") == "**bold** <b>")
        let limit = AIToolsUpdateText.nameLimit
        #expect(AIToolsUpdateText.plain(String(repeating: "x", count: limit)).count == limit)
        #expect(AIToolsUpdateText.plain(String(repeating: "x", count: limit + 1)) == String(repeating: "x", count: limit) + "…")
    }

    @Test func aVersionThatCannotBeOrderedIsNotCalledNewer() {
        #expect(AIToolsUpdateText.orderNote(for: Samples.plan()) == nil)
        let revision = Samples.plan(installedRevision: "0123456789ab", candidate: .revision("ba9876543210"))
        #expect(AIToolsUpdateText.orderNote(for: revision) != nil)
        withLanguage(.pl) {
            #expect(AIToolsUpdateText.rows(for: revision).first?.value == "1.9.0 (0123456789ab) → ba9876543210")
        }
    }

    @Test func onlyAPluginWithSomethingElseInItsCatalogOffersAnUpdate() {
        #expect(AIToolsSamples.plugin(comparison: .newer).updateOffer(rules: [:]) != nil)
        #expect(AIToolsSamples.plugin(comparison: .notComparable(.versionsWithoutOrder)).updateOffer(rules: [:]) != nil)
        #expect(AIToolsSamples.plugin(comparison: .equal).updateOffer(rules: [:]) == nil)
        #expect(AIToolsSamples.plugin(comparison: .older).updateOffer(rules: [:]) == nil)
        #expect(AIToolsSamples.plugin(comparison: .noData(.catalogDamaged)).updateOffer(rules: [:]) == nil)
        #expect(AIToolsSamples.plugin(id: .incomplete(text: "x", position: 0), comparison: .newer).updateOffer(rules: [:]) == nil)
    }
}
