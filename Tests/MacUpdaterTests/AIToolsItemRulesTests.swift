import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("rules of AI items")
struct AIToolsItemRulesTests {
    private static let revisionA = String(repeating: "a1", count: 20)
    private static let revisionB = String(repeating: "b2", count: 20)
    private static let digestA = "sha256:" + String(repeating: "0f", count: 32)
    private static let digestB = "sha256:" + String(repeating: "f0", count: 32)

    private let item = AIToolsItem.skill(name: "review", agent: .claudeCode)

    private func rules(_ policy: UpdatePolicy, exact: Bool? = nil) -> [String: UpdatePolicyEntry] {
        [item.key: UpdatePolicyEntry(key: item.key, displayName: "review", policy: policy,
                                     holdsExactVersion: exact)]
    }

    private func installed(version: String? = nil, revision: String? = nil) -> AIToolsInstalledFacts {
        AIToolsInstalledFacts(version: version, gitCommitSha: revision)
    }

    // MARK: which update is hidden

    @Test func withoutARuleNothingIsHidden() {
        #expect(!AIToolsItemRules.hides(item, offering: .version("2.0.0"), rules: [:]))
    }

    @Test func ignoredItemHidesEveryOfferAlsoAnUnknownOne() {
        #expect(AIToolsItemRules.hides(item, offering: .version("2.0.0"), rules: rules(.ignored)))
        #expect(AIToolsItemRules.hides(item, offering: nil, rules: rules(.ignored)))
    }

    @Test func skippingTwoOffersThreeAgain() {
        let skipped = rules(.skipped(version: "2"))
        #expect(AIToolsItemRules.hides(item, offering: .version("2"), rules: skipped))
        #expect(!AIToolsItemRules.hides(item, offering: .version("3"), rules: skipped))
        #expect(!AIToolsItemRules.hides(item, offering: nil, rules: skipped))
    }

    @Test func skippingOneBuildOffersTheNextBuild() {
        let skipped = rules(.skipped(version: "1.0.0+1"))
        #expect(!AIToolsItemRules.hides(item, offering: .version("1.0.0+2"), rules: skipped))
    }

    @Test func skippedRevisionIsRecognisedByItsShortForm() {
        let skipped = rules(.skipped(version: Self.revisionA))
        let short = String(Self.revisionA.prefix(12))
        #expect(AIToolsItemRules.hides(item, offering: .revision(short), rules: skipped))
        #expect(!AIToolsItemRules.hides(item, offering: .revision(Self.revisionB), rules: skipped))
    }

    @Test(arguments: [("1.9.0", false), ("2.0.0", false), ("2.0", false), ("2.0.1", true), ("nightly", true)])
    func upperLimitShowsOnlyWhatIsProvablyWithinIt(offered: String, isHidden: Bool) {
        let limited = rules(.pinned(version: "2.0.0"))
        #expect(AIToolsItemRules.hides(item, offering: .version(offered), rules: limited) == isHidden)
    }

    @Test func exactVersionHidesAlsoAnOlderOne() {
        let held = rules(.pinned(version: "2.0.0"), exact: true)
        #expect(AIToolsItemRules.hides(item, offering: .version("1.9.0"), rules: held))
        #expect(!AIToolsItemRules.hides(item, offering: .version("2.0.0"), rules: held))
        #expect(AIToolsItemRules.hides(item, offering: nil, rules: held))
    }

    @Test(arguments: [nil, true] as [Bool?])
    func pinnedRevisionOrDigestAllowsOnlyItself(exact: Bool?) {
        let revision = rules(.pinned(version: Self.revisionA), exact: exact)
        #expect(!AIToolsItemRules.hides(item, offering: .revision(Self.revisionA), rules: revision))
        #expect(AIToolsItemRules.hides(item, offering: .revision(Self.revisionB), rules: revision))
        #expect(AIToolsItemRules.hides(item, offering: .version("9.0.0"), rules: revision))

        let digest = rules(.pinned(version: Self.digestA), exact: exact)
        #expect(!AIToolsItemRules.hides(item, offering: .version(Self.digestA), rules: digest))
        #expect(AIToolsItemRules.hides(item, offering: .version(Self.digestB), rules: digest))
    }

    @Test func ruleOfOneInstallLeavesAnotherOfTheSameName() {
        let other = AIToolsItem.skill(name: "review", agent: .codex)
        #expect(!AIToolsItemRules.hides(other, offering: .version("2.0.0"), rules: rules(.ignored)))
        #expect(AIToolsItemRules.standing(of: other, installed: installed(version: "3.0.0"),
                                          rules: rules(.pinned(version: "1.0.0"))) == .kept)
    }

    // MARK: a change made outside Wega

    @Test func versionAboveTheUpperLimitBreaksIt() {
        let limited = rules(.pinned(version: "2.0.0"))
        #expect(AIToolsItemRules.standing(of: item, installed: installed(version: "2.1.0"), rules: limited)
            == .broken(installed: .version("2.1.0")))
        #expect(AIToolsItemRules.standing(of: item, installed: installed(version: "1.0.0"), rules: limited) == .kept)
    }

    @Test func anyOtherVersionBreaksAnExactRule() {
        let held = rules(.pinned(version: "2.0.0"), exact: true)
        #expect(AIToolsItemRules.standing(of: item, installed: installed(version: "1.0.0"), rules: held)
            == .broken(installed: .version("1.0.0")))
        #expect(AIToolsItemRules.standing(of: item, installed: installed(version: "2.0.0"), rules: held) == .kept)
    }

    @Test func anotherRevisionBreaksAPin() {
        let pinned = rules(.pinned(version: Self.revisionA))
        #expect(AIToolsItemRules.standing(of: item, installed: installed(revision: Self.revisionB), rules: pinned)
            == .broken(installed: .revision(Self.revisionB)))
        #expect(AIToolsItemRules.standing(
            of: item, installed: installed(version: "1.0.0", revision: Self.revisionA), rules: pinned) == .kept)
    }

    @Test func installingTheSkippedVersionBreaksTheSkip() {
        let skipped = rules(.skipped(version: "2.0.0"))
        #expect(AIToolsItemRules.standing(of: item, installed: installed(version: "2.0.0"), rules: skipped)
            == .broken(installed: .version("2.0.0")))
        #expect(AIToolsItemRules.standing(of: item, installed: installed(version: "3.0.0"), rules: skipped) == .kept)
    }

    @Test func unknownInstallIsNeitherKeptNorBroken() {
        for policy in [UpdatePolicy.pinned(version: "2.0.0"), .skipped(version: "2.0.0")] {
            #expect(AIToolsItemRules.standing(of: item, installed: installed(), rules: rules(policy))
                == .notEstablished)
        }
        #expect(AIToolsItemRules.standing(of: item, installed: installed(version: "nightly"),
                                          rules: rules(.pinned(version: "2.0.0"))) == .notEstablished)
    }

    @Test func ignoredItemHasNothingToBreak() {
        #expect(AIToolsItemRules.standing(of: item, installed: installed(version: "3.0.0"),
                                          rules: rules(.ignored)) == .kept)
    }

    // MARK: saved rules

    private static let savedByTheCurrentFormat = """
    [{"key":"c:zoom","displayName":"Zoom","policy":{"ignored":{}}},
     {"key":"c:parallels","displayName":"Parallels","policy":{"pinned":{"version":"18.0"}}},
     {"key":"f:wget","displayName":"wget","policy":{"skipped":{"version":"1.25.0"}}}]
    """

    @Test func rulesSavedBeforeDecodeAndActAsBefore() throws {
        let saved = Data(Self.savedByTheCurrentFormat.utf8)
        let entries = try JSONDecoder().decode([UpdatePolicyEntry].self, from: saved)

        #expect(entries == [
            UpdatePolicyEntry(key: "c:zoom", displayName: "Zoom", policy: .ignored),
            UpdatePolicyEntry(key: "c:parallels", displayName: "Parallels", policy: .pinned(version: "18.0")),
            UpdatePolicyEntry(key: "f:wget", displayName: "wget", policy: .skipped(version: "1.25.0")),
        ])
        let policies = Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0.policy) })
        #expect(!UpdatePlanner.isSuppressed(key: "c:parallels", availableVersion: "17.0", policies: policies))
        #expect(UpdatePlanner.isSuppressed(key: "c:parallels", availableVersion: "19.0", policies: policies))

        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entries)) as? [NSDictionary]
        let read = try JSONSerialization.jsonObject(with: saved) as? [NSDictionary]
        #expect(written == read)
    }

    @Test func exactRuleSurvivesSaving() throws {
        let entries = Array(rules(.pinned(version: "2.0.0"), exact: true).values)
        let data = try JSONEncoder().encode(entries)
        #expect(try JSONDecoder().decode([UpdatePolicyEntry].self, from: data) == entries)
    }
}
