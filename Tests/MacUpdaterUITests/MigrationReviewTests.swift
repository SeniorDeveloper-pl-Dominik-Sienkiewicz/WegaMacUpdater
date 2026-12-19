import Foundation
import Testing
import MacUpdaterCore
@testable import WegaMacUpdater

@Suite("Reviewing a Homebrew takeover") @MainActor
struct MigrationReviewTests {
    private var app: ApplicationInfo {
        ApplicationInfo(path: URL(fileURLWithPath: "/Applications/Example.app"), name: "Example",
                        bundleIdentifier: "org.example.demo", version: "1", installDate: nil, updateDate: nil,
                        isManagedByBrew: false, caskToken: "example", caskMatchProvenance: .displayName)
    }

    @Test func openingAReviewDoesNotMigrateAndConfirmationCanOnlyBeConsumedOnce() {
        let store = MigrationStore()
        store.status = .results
        store.candidates = [app]
        let review = MigrationReview(app: app, correlation: .unknown)
        review.open(in: store)
        #expect(store.confirmingApp == app)
        #expect(store.migrating == nil)
        #expect(review.confidence == .medium)
        #expect(review.confirm(in: store) == app)
        #expect(store.confirmingApp == nil)
        #expect(review.confirm(in: store) == nil)
    }

    @Test func aReplacedCandidateAndAnAlreadyMigratedTokenCannotReuseConsent() {
        let store = MigrationStore()
        store.status = .results
        store.candidates = [app]
        let review = MigrationReview(app: app, correlation: .unknown)
        review.open(in: store)
        store.candidates[0].version = "2"
        #expect(review.confirm(in: store) == nil)
        store.candidates = [app]
        review.open(in: store)
        store.migrated.insert("example")
        #expect(review.confirm(in: store) == nil)
    }

    @Test func publisherConflictAndMissingProvenanceBlockConfirmation() {
        let conflict = CaskPublisherCorrelation(installedAppTeamID: "APP", caskExpectedTeamID: "OTHER")
        #expect(MigrationReview(app: app, correlation: conflict).isBlocked)
        var unknown = app
        unknown.caskMatchProvenance = nil
        #expect(MigrationReview(app: unknown, correlation: .unknown).isBlocked)
    }
}
