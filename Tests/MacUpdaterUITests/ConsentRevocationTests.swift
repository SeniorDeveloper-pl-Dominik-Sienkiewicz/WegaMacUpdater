import Foundation
import MacUpdaterCore
import Testing
import WegaTestSupport
@testable import WegaMacUpdater

@MainActor
@Suite("Consent remains independent of visibility and can be withdrawn during preparation")
struct ConsentRevocationTests {
    @Test func aVisibilityRuleCannotGrantOrReinstateConsent() {
        let (defaults, teardown) = TestDefaults.isolated("consent-visibility")
        defer { teardown() }
        let policies = UpdatePolicyStore(defaults: defaults)
        let consents = BackgroundUpdateOptInStore(defaults: defaults)
        policies.ignore(key: "c:editor", name: "Editor")
        #expect(consents.tokens.isEmpty)
        consents.setOptedIn(true, token: "editor")
        policies.pin(key: "c:editor", name: "Editor", version: "2")
        #expect(consents.isOptedIn("editor"))
        consents.revoke(token: "editor")
        policies.remove(key: "c:editor")
        #expect(BackgroundUpdateOptInStore(defaults: defaults).tokens.isEmpty)
    }

    @Test func permissionWithdrawnDuringResourceCheckStopsTheRoundBeforeSnapshot() async {
        let (defaults, teardown) = TestDefaults.isolated("consent-recheck")
        defer { teardown() }
        let consents = BackgroundUpdateOptInStore(defaults: defaults)
        consents.setOptedIn(true, token: "editor")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let operations = UpdateOperationStore(rootDirectory: root)
        let updater = BackgroundUpdater(dependencies: .init(
            optedInTokens: { consents.tokens },
            allowsRound: { true },
            loadPreflight: { _ in
                BackgroundUpdatePreflight(
                    profiles: [.init(token: "editor", artifacts: [.init(kind: .app)])],
                    downloads: [.init(token: "editor", url: "https://example.test/editor.zip", sha256: String(repeating: "a", count: 64))],
                    appPaths: ["editor": root.appendingPathComponent("Editor.app")]
                )
            },
            runningTokens: { _ in [] },
            probeDownloadSizes: { _, _ in [:] },
            performWrite: { await $0() },
            acquireMutex: { true },
            releaseMutex: {},
            policies: { [:] },
            resourceDecision: { _, _, _ in
                consents.revoke(token: "editor")
                return .allow
            },
            publisherVetoes: { _, _ in [:] },
            beginOperation: {
                Issue.record("A revoked consent must stop before creating the operation")
                return operations.begin(trigger: .background)
            },
            snapshot: { _, _, _ in [:] },
            removeOperation: { _ in },
            runBrew: { _ in
                Issue.record("A revoked consent must never invoke Homebrew")
                return .init(exitCode: 1, failedTokens: ["editor"], errorLines: [])
            },
            recordAppManagementDenial: {},
            clearAppManagementDenial: {},
            verify: { _, _, _, _ in [:] },
            outdatedGreedy: { .init(formulae: [], casks: []) },
            notify: { _ in }
        ))
        let result = await updater.runIfEligible(candidates: ["editor"], policies: [:])
        #expect(!consents.isOptedIn("editor"))
        #expect(result.isEmpty)
        #expect(operations.operations().isEmpty)
    }
}
