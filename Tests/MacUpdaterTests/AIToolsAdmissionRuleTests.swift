import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport

@Suite("Admission of one AI tool update")
struct AIToolsAdmissionRuleTests {
    private static let complete = AIToolsContentChanges(changes: [], isComplete: true)

    private static func facts(
        conflict: Bool? = false, localChanges: Bool? = false, demands: Set<AIToolsVendorDemand>? = []
    ) -> AIToolsAdmissionFacts {
        AIToolsAdmissionFacts(hasSourceConflict: conflict, hasLocalChanges: localChanges, vendorDemands: demands)
    }

    private static func admission(
        of plan: AIToolsOperationPlan,
        facts: AIToolsAdmissionFacts = facts(),
        consent: AIToolsUpdateConsent? = nil
    ) async -> AIToolsAdmission {
        await AIToolsAdmissionRule { _ in facts }.admission(of: plan, consent: consent)
    }

    private static func changes(_ parts: [(AIToolsContentChange.Part, AIToolsContentChange.Kind)]) -> AIToolsContentChanges {
        AIToolsContentChanges(
            changes: parts.map { AIToolsContentChange(part: $0.0, kind: $0.1, name: "Stop") }, isComplete: true
        )
    }

    // MARK: - refusals

    struct Refused: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let refusal: AIToolsRefusal
        var plan = AIToolsPlanSamples.plan()
        var facts = AIToolsAdmissionRuleTests.facts()
    }

    static let refused = [
        Refused(testDescription: "managed scope", refusal: .managedScope, plan: AIToolsPlanSamples.plan(scope: .managed)),
        Refused(testDescription: "project scope", refusal: .otherScope, plan: AIToolsPlanSamples.plan(scope: .project)),
        Refused(testDescription: "local scope", refusal: .otherScope, plan: AIToolsPlanSamples.plan(scope: .local)),
        Refused(testDescription: "unknown scope", refusal: .otherScope, plan: AIToolsPlanSamples.plan(scope: .other("synced"))),
        Refused(
            testDescription: "plugin name that reads as an option", refusal: .nameNotAccepted,
            plan: AIToolsPlanSamples.plan(key: "--yes@sample-tools")
        ),
        Refused(
            testDescription: "catalog name that reads as an option", refusal: .nameNotAccepted,
            plan: AIToolsPlanSamples.plan(key: "formatter@-sample")
        ),
        Refused(
            testDescription: "Git catalog without an address", refusal: .sourceUnknown,
            plan: AIToolsPlanSamples.plan(source: AIToolsCatalogSource(kind: .git, address: nil))
        ),
        Refused(
            testDescription: "catalog of an unknown kind", refusal: .sourceUnknown,
            plan: AIToolsPlanSamples.plan(source: AIToolsCatalogSource(kind: .other, address: nil))
        ),
        Refused(testDescription: "sources not compared", refusal: .sourceUnknown, facts: facts(conflict: nil)),
        Refused(testDescription: "demands not known", refusal: .sourceUnknown, facts: facts(demands: nil)),
        Refused(testDescription: "two sources", refusal: .sourceConflict, facts: facts(conflict: true)),
        Refused(
            testDescription: "no installed version or revision", refusal: .installUnknown,
            plan: AIToolsPlanSamples.plan(installedVersion: "unknown")
        ),
        Refused(testDescription: "edited files", refusal: .localChanges, facts: facts(localChanges: true)),
        Refused(testDescription: "vendor's command", refusal: .vendorDemandsCommand, facts: facts(demands: [.command])),
        Refused(
            testDescription: "vendor's command, edits not known", refusal: .vendorDemandsCommand,
            facts: facts(localChanges: nil, demands: [.command])
        ),
        Refused(testDescription: "sign-in at the vendor", refusal: .vendorDemandsCredentials, facts: facts(demands: [.credentials])),
    ]

    /// Agreeing to every point answers no other question.
    @Test(arguments: refused)
    func refusalNamesItsReasonAlsoWithConsent(_ row: Refused) async {
        for consent in [nil, AIToolsUpdateConsent(points: Set(AIToolsConsentPoint.allCases), plan: row.plan)] {
            #expect(await Self.admission(of: row.plan, facts: row.facts, consent: consent) == .refused(row.refusal))
        }
    }

    @Test func everyRefusalHasACase() {
        #expect(AIToolsRefusal.allCases.allSatisfy { refusal in Self.refused.contains { $0.refusal == refusal } })
    }

    @Test func factsAreAskedForThePluginOfThePlan() async {
        let edited = AIToolsPlanSamples.identity("edited@sample-tools")
        let rule = AIToolsAdmissionRule { Self.facts(localChanges: $0 == edited) }
        #expect(await rule.admission(of: AIToolsPlanSamples.plan(key: "edited@sample-tools"), consent: nil) == .refused(.localChanges))
        #expect(await rule.admission(of: AIToolsPlanSamples.plan(), consent: nil) == .admitted)
    }

    // MARK: - admitted

    @Test func knownUpdateWithoutNewHooksIsAdmitted() async {
        let plans = [
            AIToolsPlanSamples.plan(),
            AIToolsPlanSamples.plan(installedVersion: nil, installedRevision: "a1b2c3d4e5f6"),
            AIToolsPlanSamples.plan(source: AIToolsCatalogSource(kind: .folder, address: nil)),
            AIToolsPlanSamples.plan(changes: Self.changes([(.hook, .removed), (.script, .changed), (.mcpServer, .added)])),
        ]
        for plan in plans {
            #expect(await Self.admission(of: plan) == .admitted)
        }
    }

    // MARK: - hooks

    @Test func newChangedOrUncomparedHooksWaitForConsentToThatVeryPlan() async {
        let rows = [
            Self.changes([(.instruction, .changed), (.hook, .added)]),
            Self.changes([(.hook, .changed)]),
            .unverified,
        ]
        for changes in rows {
            let plan = AIToolsPlanSamples.plan(changes: changes)
            let earlier = AIToolsPlanSamples.plan(candidate: .version("1.9.5"), changes: changes)
            #expect(await Self.admission(of: plan) == .needsConsent([.hooks]))
            #expect(await Self.admission(of: plan, consent: AIToolsUpdateConsent(points: [.hooks], plan: earlier)) == .needsConsent([.hooks]))
            #expect(await Self.admission(of: plan, consent: AIToolsUpdateConsent(points: [.hooks], plan: plan)) == .admitted)
        }
    }

    // MARK: - edits that could not be checked

    @Test func editsThatCouldNotBeCheckedWaitForTheirOwnConsent() async {
        let facts = Self.facts(localChanges: nil)
        let plan = AIToolsPlanSamples.plan()
        let hooked = AIToolsPlanSamples.plan(changes: Self.changes([(.hook, .added)]))

        #expect(await Self.admission(of: plan, facts: facts) == .needsConsent([.uncheckedEdits]))
        #expect(await Self.admission(of: hooked, facts: facts) == .needsConsent([.hooks, .uncheckedEdits]))
        #expect(await Self.admission(
            of: hooked, facts: facts, consent: AIToolsUpdateConsent(points: [.hooks], plan: hooked)
        ) == .needsConsent([.uncheckedEdits]))
        #expect(await Self.admission(
            of: hooked, facts: facts, consent: AIToolsUpdateConsent(points: [.hooks, .uncheckedEdits], plan: hooked)
        ) == .admitted)
        #expect(await Self.admission(
            of: plan, facts: facts, consent: AIToolsUpdateConsent(points: [.uncheckedEdits], plan: hooked)
        ) == .needsConsent([.uncheckedEdits]))
    }

    // MARK: - what stays closed around the admission

    @Test func noAIToolsSourceAnswersAQuestionForTheUser() throws {
        let folder = PackageSourceLocator.packageRoot().appendingPathComponent("Sources/MacUpdaterCore/AITools")
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        try #require(files.contains { $0.lastPathComponent == "AIToolsAdmissionRule.swift" })
        for file in files {
            var text = try String(contentsOf: file, encoding: .utf8)
            // It recognises the option in a configuration somebody else wrote, and starts nothing.
            if file.lastPathComponent == "MCPConfigEntry.swift", !text.contains("ProcessRequest") { continue }
            // The Skills CLI gives no JSON answer without it. The user agrees in Wega's own preview first.
            if file.lastPathComponent == "SkillCLIChangeProvider.swift" {
                let update = #"["update", name, "-g", "-y", "--json"]"#
                #expect(text.components(separatedBy: update).count == 2, "exactly one confirmed update")
                text = text.replacingOccurrences(of: update, with: "")
            }
            for option in ["\"-y\"", "--yes", "--accept-command"] {
                #expect(!text.contains(option), "\(file.lastPathComponent) holds \(option)")
            }
        }
    }

    @Test func neitherABackgroundRoundNorUpdateAllTakesAnAIItem() {
        let identity = AIToolsPlanSamples.identity()
        let items: [AIToolsItem] = [
            .plugin(identity, of: .claudeCode), .skill(name: "review", agent: nil), .agentCLI(.claudeCode),
            .mcpServer(name: "files", agent: .claudeCode, scope: .user),
            .editorExtension(id: "sample.tool", editor: .claudeCode, profile: nil), .model(name: "sample:7b"),
        ]
        let keys = items.map(\.key)
        let cask = "sample-cask"
        let picked = BackgroundUpdatePlanner.eligibleTokens(.init(
            candidates: keys + [identity.claudeKey, cask],
            profiles: [cask: CaskArtifactProfile(token: cask, artifacts: [CaskArtifact(kind: .app)])],
            downloads: [cask: CaskDownloadInfo(token: cask, url: "https://example.test/a.dmg", sha256: String(repeating: "a", count: 64))],
            optedIn: Set(keys + [identity.claudeKey, cask]),
            runningProcessTokens: [],
            policies: [:]
        ))
        #expect(picked == [cask])

        let commands = UpdatePlanner.commands(for: UpdatePlanner.plan(selectedKeys: Set(keys + ["c:\(cask)"])))
        #expect(commands == [UpdatePlanner.caskUpgradeCommand(tokens: [cask])])
    }
}
