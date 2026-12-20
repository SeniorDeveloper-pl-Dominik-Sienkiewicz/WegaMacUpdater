import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Source evidence in the installation inspector")
struct InstallationEvidenceTests {
    private let app = ApplicationInfo(
        path: URL(fileURLWithPath: "/Applications/Sample.app"), name: "Sample",
        bundleIdentifier: "org.example.sample", version: "1", installDate: nil, updateDate: nil,
        isManagedByBrew: true, caskToken: "sample", caskMatchProvenance: .installedToken
    )
    private let now = Date(timeIntervalSinceReferenceDate: 700_000_000)

    @Test(arguments: [
        InstallationSourceCheck(source: "Sparkle", outcome: .current),
        InstallationSourceCheck(source: "Sparkle", outcome: .outdated, availableVersion: "3"),
    ])
    func disagreementRequiresAttentionWithoutLosingTheUpdate(_ second: InstallationSourceCheck) {
        let check = InstallationCheck(app: app, sources: [
            .init(source: "Homebrew", outcome: .outdated, availableVersion: "2"), second,
        ], checkedAt: now)
        let state = InventoryCheckPresentation(app: app, check: check, policies: [:], now: now)
        #expect(state.status == .updateAvailable)
        #expect(state.needsAttention)
        #expect(state.conflictNote != nil)
        #expect(state.evidence.confidence == .limited)
    }

    @Test func confidenceRequiresFreshConsistentEvidenceForTheSameCopy() {
        var check = InstallationCheck(app: app, sources: [
            .init(source: "Homebrew", outcome: .outdated, availableVersion: "2.0"),
            .init(source: "Sparkle", outcome: .outdated, availableVersion: "2.0.0"),
        ], checkedAt: now)
        check.caskToken = app.caskToken
        func presentation(_ copy: ApplicationInfo, age: TimeInterval = 0) -> InventoryCheckPresentation {
            InventoryCheckPresentation(app: copy, check: check, policies: [:], now: now.addingTimeInterval(age))
        }
        #expect(presentation(app, age: 86_400).evidence.confidence == .strong)
        #expect(presentation(app, age: 86_401).evidence.confidence == .unknown)
        #expect(presentation(app).conflictNote == nil)
        var copy = app
        copy.path = URL(fileURLWithPath: "/Alternate/Sample.app")
        #expect(presentation(copy).evidence.confidence == .unknown)
        copy = app
        copy.caskMatchProvenance = .displayName
        #expect(presentation(copy).evidence.confidence == .limited)
        check.sources.append(.init(source: "vendor", outcome: .failed))
        #expect(presentation(app).evidence.confidence == .limited)
        check.sources = [.init(source: "Homebrew", outcome: .notChecked)]
        #expect(presentation(app).evidence.confidence == .unknown)
    }

    @Test func anUnconfirmedCaskAndDuplicateAnswersDoNotEstablishAMultiSourceConflict() {
        var check = InstallationCheck(app: app, sources: [
            .init(source: "Sparkle", outcome: .current),
            .init(source: "Sparkle", outcome: .outdated, availableVersion: "3"),
        ], checkedAt: now)
        check.unconfirmedCaskToken = app.caskToken
        let state = InventoryCheckPresentation(app: app, check: check, policies: [:], now: now)
        #expect(state.conflictNote == nil)
        #expect(state.evidence.confidence == .limited)
    }
}
