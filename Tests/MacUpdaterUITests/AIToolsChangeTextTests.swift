import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

/// What the user reads before and after a change: a wrong claim here would be a wrong consent, a
/// false promise or a false success.
@Suite("AI tools change words")
struct AIToolsChangeTextTests {
    private typealias Samples = AIToolsChangeSamples

    private static let blocks: [AIToolsChangeBlock] = [
        .itemMissing, .unreadable, .notSupported, .toolMissing, .toolVersionUnchecked, .localChanges, .recordUnreadable,
        .noTrackedBranch, .diverged, .repositoryShared, .repositoryHooks, .offline, .accessDenied, .sourceGone,
        .serverNotRunning, .cloudModel, .ownVariant, .copyTooLarge, .noSpaceForCopy, .copyNotVerified, .copyGone,
        .copyDamaged, .resultUnknown, .editedLater, .newerOperation, .permissionsChanged, .heldByRule,
        .postponed([.lowBattery]), .postponed([.meteredNetwork]),
    ] + AIToolsSkillNoBasis.allCases.map(AIToolsChangeBlock.noBasis)

    /// Offline, no access and a removed source among them.
    @Test(arguments: [AppLanguage.pl, .en])
    func everyReasonHasItsOwnWords(_ language: AppLanguage) {
        withLanguage(language) {
            let halts: [AIToolsChangeHalt] = [.stopped, .alreadyRunning, .stateUnreadable, .changed, .needsConsent, .startNotSaved, .earlierChangeOpen]
            let all = Self.blocks.map(AIToolsChangeText.text) + halts.map(AIToolsChangeRunText.text)
            #expect(Set(all).count == all.count)
        }
    }

    @Test func everyReasonToPostponeIsNamed() {
        withLanguage(.pl) {
            let text = AIToolsChangeText.text(.postponed([.lowBattery, .meteredNetwork]))
            #expect(text.contains(PostponeReason.lowBattery.localizedMessage))
            #expect(text.contains(PostponeReason.meteredNetwork.localizedMessage))
        }
    }

    /// The usual words blame the disk, but here nobody knows which disk it is.
    @Test func anUnknownPlaceOfTheModelsIsSaidAsSuch() {
        withLanguage(.pl) {
            let text = AIToolsChangeText.text(.postponed([.diskSpaceUnknown]))
            #expect(!text.contains(PostponeReason.diskSpaceUnknown.localizedMessage))
            #expect(text.contains("gdzie Ollama trzyma modele"))
            let sized = Samples.plan(Samples.model, method: .ollama)
            let unsized = Samples.plan(Samples.model, method: .ollama, consents: [.unknownTransferSize])
            #expect(AIToolsChangeText.unknownSpace(sized) == nil)
            #expect(AIToolsChangeText.unknownSpace(unsized) != nil)
        }
    }

    /// Git cannot tell a private source from a missing one, and a model may never have been in the registry.
    @Test func aSourceThatIsNotReachedIsNotCalledRemoved() {
        withLanguage(.pl) {
            let denied = AIToolsChangeText.text(.accessDenied)
            #expect(denied.contains("prywatne albo już go nie ma"))
            #expect(denied.contains("Nie używam zapisanych haseł ani kluczy SSH"))
            let gone = AIToolsChangeText.text(.sourceGone)
            #expect(!gone.contains("usunięt"))
            #expect(gone.contains("nigdy go tam nie było"))
        }
    }

    // MARK: - Content nobody checked

    @Test func theConsentNamesWhatComesUncheckedWithEachKind() {
        withLanguage(.pl) {
            let skill = Samples.plan(consents: [.uncheckedContent])
            let tool = Samples.plan(Samples.tool, method: .uv, consents: [.uncheckedContent])
            #expect(AIToolsChangeText.consent(.uncheckedContent, to: skill).contains("instrukcje i skrypty"))
            #expect(AIToolsChangeText.consent(.uncheckedContent, to: tool).contains("pakiet"))

            #expect(AIToolsChangeText.precaution(skill)?.contains("agenci") == true)
            let warning = AIToolsChangeText.precaution(tool) ?? ""
            #expect(warning.contains("uruchomić własny kod"))
            #expect(warning.contains("Zamknij najpierw programy"))
            #expect(warning.contains("może zepsuć"))
            #expect(warning.contains("zastąpić plik o tej samej nazwie"))
        }
    }

    @Test func nothingIsWarnedOfWithoutUncheckedContent() {
        #expect(AIToolsChangeText.precaution(Samples.plan()) == nil)
        #expect(AIToolsChangeText.precaution(Samples.plan(Samples.model, method: .ollama, consents: [.unknownTransferSize])) == nil)
    }

    @Test func stoppingAToolWarnsThatItMayBreak() {
        withLanguage(.pl) {
            #expect(AIToolsChangeRunText.stopNote(Samples.plan(Samples.tool, method: .uv))?.contains("może zepsuć") == true)
        }
    }

    // MARK: - The way back

    @Test func anUndoThatDidNotGoThroughMayBeTriedAgain() {
        withLanguage(.pl) {
            let undo = Samples.plan(undoes: UUID(), method: .restore)
            for outcome in AIToolsOperationOutcome.allCases {
                #expect(sentence(undo, outcome, .failed).contains("Możesz spróbować jeszcze raz.")
                    == (outcome == .failed || outcome == .unchanged), "\(outcome)")
            }
            #expect(!sentence(Samples.plan(), .failed, .failed).contains("Możesz spróbować"))
        }
    }

    @Test func onlyAPlanWithACopyPromisesAWayBackAndOnlyForSevenDays() {
        withLanguage(.pl) {
            #expect(AIToolsChangeText.wayBack(Samples.plan(recovery: Samples.scope)).contains("Przez 7 dni"))
            for plan in [Samples.plan(), Samples.plan(Samples.tool, method: .uv), Samples.download()] {
                #expect(AIToolsChangeText.wayBack(plan).hasPrefix("Nie umiem tego cofnąć."))
                #expect(AIToolsChangeRunText.wayBack(.init(plan: plan, end: .ended(.updated, command: .done))) == nil)
            }
        }
    }

    @Test func theEndMentionsTheCopyUnlessNothingChanged() {
        let plan = Samples.plan(recovery: Samples.scope)
        for outcome in AIToolsOperationOutcome.allCases {
            let text = AIToolsChangeRunText.wayBack(.init(plan: plan, end: .ended(outcome, command: .done)))
            #expect((text != nil) == [.updated, .otherTarget, .unconfirmed].contains(outcome), "\(outcome)")
        }
        #expect(AIToolsChangeRunText.wayBack(.init(plan: plan, end: .notStarted(.stopped))) == nil)
        withLanguage(.pl) {
            let text = AIToolsChangeRunText.announcement(.init(plan: plan, end: .ended(.unconfirmed, command: .tooLong)))
            #expect(text.contains("cofnąć"))
        }
    }

    @Test func anUndoOfAnUnknownStateSaysSo() {
        withLanguage(.pl) {
            let unknown = Samples.plan(undoes: UUID(), method: .restore, installed: .init())
            #expect(AIToolsChangeText.unknownNow(unknown)?.contains("Nie wiem dokładnie") == true)
            #expect(AIToolsChangeText.unknownNow(unknown)?.contains("sprzed aktualizacji") == true)
            #expect(AIToolsChangeText.unknownNow(Samples.plan(undoes: UUID(), method: .restore)) == nil)
            #expect(AIToolsChangeText.unknownNow(Samples.plan(installed: .init())) == nil)
        }
    }

    // MARK: - A Skills CLI update

    @Test(arguments: [AppLanguage.pl, .en])
    func aStartedSkillsCLIUpdateSaysThatItCannotBeStopped(_ language: AppLanguage) {
        withLanguage(language) {
            let plan = Samples.plan()
            let stopping = AIToolsChangeRunText.title(plan, at: .copying, isStopping: true)
            for step in [nil, .checking, .copying] as [AIToolsChangeStep?] {
                #expect(AIToolsChangeRunText.canStop(plan, at: step))
                #expect(AIToolsChangeRunText.stopNote(plan, at: step) == nil)
            }
            for step in [AIToolsChangeStep.changing(nil), .verifying] {
                #expect(!AIToolsChangeRunText.canStop(plan, at: step))
                #expect(AIToolsChangeRunText.stopNote(plan, at: step)?.contains(language == .pl ? "nie zatrzymam" : "can't stop") == true)
                #expect(AIToolsChangeRunText.title(plan, at: step, isStopping: true) != stopping)
            }
            #expect(AIToolsChangeRunText.canStop(Samples.download(), at: .changing(nil)))
            #expect(AIToolsChangeRunText.canStop(Samples.plan(Samples.tool, method: .uv), at: .changing(nil)))
        }
    }

    @Test func onlyASkillsCLIUpdateAsksNotToEditTheSkill() {
        withLanguage(.pl) {
            #expect(AIToolsChangeText.editWarning(Samples.plan())?.contains("Nie zmieniaj") == true)
            for plan in [Samples.plan(method: .git), Samples.plan(undoes: UUID(), method: .restore), Samples.download()] {
                #expect(AIToolsChangeText.editWarning(plan) == nil)
            }
        }
    }

    // MARK: - The plan

    @Test func anUnknownCandidateIsSaidOpenly() {
        withLanguage(.pl) {
            #expect(AIToolsChangeText.rows(for: Samples.download()).map(\.value)
                == ["Model · Ollama", "aaaaaaaaaaaa", "nie wiem, co przyjdzie"])
        }
    }

    @Test func aRevisionStandsBesideAVersionThatDoesNotShowTheDifference() {
        func values(_ now: String, _ next: String) -> [String] {
            AIToolsChangeText.rows(for: Samples.plan(installed: .init(version: now, revision: Samples.old),
                                                     candidate: .init(version: next, revision: Samples.new))).dropFirst().map(\.value)
        }
        #expect(values("1.0", "2.0") == ["1.0", "2.0"])
        #expect(values("1.0", "1.0") == ["1.0 (aaaaaaaaaaaa)", "1.0 (bbbbbbbbbbbb)"])
    }

    @Test func aModelIsNamedWithoutTheAddressOfItsRegistry() {
        #expect(AIToolsChangeText.name(.model(name: "registry.example:5000/team/sample:7b")) == "team/sample:7b")
        #expect(AIToolsChangeText.name(.model(name: "team/sample:7b")) == "team/sample:7b")
        #expect(AIToolsChangeText.name(.model(name: "sample:7b")) == "sample:7b")
    }

    // MARK: - The transfer

    @Test func thereIsNoFractionWithoutATrustworthyTotal() {
        func fraction(_ completed: Int64, _ total: Int64?) -> Double? {
            AIToolsChangeRunText.fraction(.changing(.init(completedBytes: completed, totalBytes: total)))
        }
        #expect(fraction(25, 100) == 0.25)
        #expect(fraction(100, 100) == 1)
        #expect(fraction(25, nil) == nil)
        #expect(fraction(0, 0) == nil)
        #expect(fraction(101, 100) == nil)
        #expect(AIToolsChangeRunText.fraction(.changing(nil)) == nil)
        #expect(AIToolsChangeRunText.fraction(.verifying) == nil)
    }

    @Test func aTransferWithoutATotalSaysThatTheRestIsUnknown() {
        withLanguage(.pl) {
            func text(_ total: Int64?) -> String {
                AIToolsChangeRunText.text(.changing(.init(completedBytes: 5_000_000, totalBytes: total)), of: Samples.download())
            }
            #expect(text(nil).contains("Nie wiem, ile jeszcze zostało"))
            #expect(!text(20_000_000).contains("Nie wiem"))
        }
    }

    // MARK: - The end

    private func sentence(_ plan: AIToolsChangePlan, _ outcome: AIToolsOperationOutcome, _ command: AIToolsChangeCommandEnd) -> String {
        AIToolsChangeRunText.sentence(.init(plan: plan, end: .ended(outcome, command: command)))
    }

    @Test func stoppingAModelNeverClaimsThatOllamaStopped() {
        withLanguage(.pl) {
            #expect(sentence(Samples.download(), .unchanged, .stopped)
                == "Przestałam czekać. Ollama może pobierać dalej. Pod tym tagiem jest to samo, co było.")
            #expect(AIToolsChangeRunText.title(Samples.download(), isStopping: true) == "Przestaję czekać na Ollamę…")
            #expect(AIToolsChangeRunText.stopNote(Samples.download()) != nil)
            #expect(AIToolsChangeRunText.stopNote(Samples.plan()) == nil)
        }
    }

    @Test func onlyAProvenChangeLooksLikeSuccess() {
        for plan in [Samples.plan(), Samples.download(), Samples.plan(undoes: UUID(), method: .restore)] {
            for outcome in AIToolsOperationOutcome.allCases {
                for command in AIToolsChangeCommandEnd.allCases {
                    let badge = AIToolsChangeRunText.badge(.init(plan: plan, end: .ended(outcome, command: command)))
                    #expect((badge.variant == .success) == (outcome == .updated), "\(plan.method), \(outcome), \(command)")
                }
            }
        }
    }

    @Test func theEndOfAModelFollowsItsDigest() {
        withLanguage(.pl) {
            func badge(_ outcome: AIToolsOperationOutcome) -> String {
                AIToolsChangeRunText.badge(.init(plan: Samples.download(), end: .ended(outcome, command: .done))).text
            }
            #expect(badge(.unchanged) == "Bez zmiany")
            #expect(badge(.unconfirmed) == "Nie potwierdzono")
            let planned = Samples.download(candidate: .init(revision: Samples.new))
            #expect(sentence(planned, .otherTarget, .done) == "Pod tym tagiem jest teraz co innego, niż pokazywał podgląd.")
        }
    }

    @Test func aBreakIsSaidOpenlyAndNotTriedAgain() {
        withLanguage(.pl) {
            for plan in [Samples.plan(), Samples.download()] {
                #expect(sentence(plan, .unconfirmed, .connectionLost).contains("się urwało. Sama nie próbuję drugi raz."))
            }
        }
    }

    @Test func noPathOfThePlanReachesTheScreen() {
        let plan = Samples.plan(consents: Set(AIToolsChangeConsent.allCases), recovery: Samples.scope)
        let result = AIToolsChangeResult(plan: plan, end: .ended(.updated, command: .done))
        let texts = AIToolsChangeText.rows(for: plan).map(\.value) + [AIToolsChangeText.wayBack(plan), AIToolsChangeRunText.announcement(result)]
        #expect(!texts.joined().contains("marker"))
    }

    // MARK: - No other kind

    @Test func nothingAboutTheseItemsSpeaksOfPluginsOrClaudeCode() {
        for language in [AppLanguage.pl, .en] {
            withLanguage(language) {
                for plan in [Samples.plan(), Samples.plan(Samples.tool, method: .uv), Samples.download(),
                             Samples.plan(undoes: UUID(), method: .restore)] {
                    let preview = AIToolsChangePreview(request: Samples.request(plan), finding: .ready(plan))
                    var texts = [AIToolsChangeText.title(preview), AIToolsChangeText.wayBack(plan), AIToolsChangeText.reach(plan.item) ?? "",
                                 AIToolsChangeRunText.title(plan, isStopping: false)]
                    for outcome in AIToolsOperationOutcome.allCases {
                        for command in AIToolsChangeCommandEnd.allCases {
                            texts.append(AIToolsChangeRunText.announcement(.init(plan: plan, end: .ended(outcome, command: command))))
                        }
                    }
                    let all = texts.joined(separator: " ").lowercased()
                    #expect(!all.contains("plugin") && !all.contains("claude"))
                }
            }
        }
    }

    @Test func anUndoWithoutAKnownItemStillHasATitle() {
        withLanguage(.pl) {
            let request = AIToolsChangePreview.Request(target: .undo(UUID()), item: nil, source: .skills)
            #expect(AIToolsChangeText.title(.init(request: request, finding: .blocked(.copyGone))) == "Nie cofnę tej aktualizacji")
        }
    }
}
