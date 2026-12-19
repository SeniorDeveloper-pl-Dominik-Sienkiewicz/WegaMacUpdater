import Foundation
import MacUpdaterCore

struct RunRetry: Equatable, Sendable {
    let finishedAt: Date
    let keys: Set<String>
}

struct UpdateReview: Equatable, Sendable {
    let id: UUID
    let retry: RunRetry?
    let filter: UpdateFilter
    let targets: [OutdatedItem]
    let replacements: [QueuedCaskReplacement]
    let handoffs: [ManualOutdatedApp]
    let unresolved: [OutdatedItem]
    let paths: [String: URL]
    let downloads: [String: CaskDownloadInfo]
    let profiles: [String: CaskArtifactProfile]
    let protection: [String: RollbackProtection.Verdict]
    let resolved: Set<String>
    let installations: [InstallationCheck]
    let checkedAt: Date?
    let reports: ScanSourceReports
    var keys: Set<String> { Set(targets.map(\.key)) }
    var packageItems: [OutdatedItem] {
        let manualKeys = Set(replacements.map(\.key))
        return targets.filter { !manualKeys.contains($0.key) }
    }
}

enum InspectorMode { case overview, application, queue, working, error }

extension ScanStore {
    func inspectorMode(queue: Bool) -> InspectorMode {
        if updating || status == .checking || isRefreshing { return .working }
        if queue { return .queue }
        if inspectedUpdate != nil { return .application }
        if errorMessage != nil || runReport?.holdsAttention == true || !lastScanComplete { return .error }
        return .overview
    }

    private var reviewAvailable: Bool {
        !startupRecoveryPending && status == .results && !isRefreshing && !updating && undoBusy == nil && manualBusy == nil
    }

    func retryCandidates(for filter: UpdateFilter) -> [OutdatedItem] {
        guard let report = runReport else { return [] }
        let eligible = report.entries.filter { entry in
            guard !entry.wasHeldForPassword, entry.undoneTo == nil else { return false }
            switch entry.verdict {
            case .executionFailed?, .stillOutdated?: return true
            case nil: return entry.wasSkipped
            default: return false
            }
        }
        let byKey = Dictionary(grouping: eligible, by: \.key)
        return visibleItems(for: filter).filter { item in
            guard let matches = byKey[item.key], matches.count == 1, let entry = matches.first,
                  entry.kind == item.kind, entry.name == item.name else { return false }
            return item.kind != .cask || entry.appPath == nil || entry.appPath == caskIconPaths[item.name]
        }
    }

    func makeRetryReview(_ keys: Set<String>, for filter: UpdateFilter) -> UpdateReview? {
        guard !keys.isEmpty, let runReport else { return nil }
        return makeReview(for: filter, retry: RunRetry(finishedAt: runReport.finishedAt, keys: keys))
    }

    private func snapshot(filter: UpdateFilter, id: UUID, retry: RunRetry?) -> UpdateReview {
        let targets: [OutdatedItem]
        if let retry {
            targets = retry.finishedAt == runReport?.finishedAt
                ? retryCandidates(for: filter).filter { retry.keys.contains($0.key) } : []
        } else {
            targets = updateTargets(for: filter)
        }
        let keys = Set(targets.map(\.key))
        let tokens = Set(targets.filter { $0.kind == .cask }.map(\.name))
        let handoffs = externalManualUpdates.filter { app in
            filter != .cli && (filter != .security || isSecurityApp(app))
        }
        let unresolved = filter == .cli || filter == .security ? [] : unresolvedDockerItems + unresolvedServiceItems
        return UpdateReview(
            id: id, retry: retry, filter: filter, targets: targets,
            replacements: queueableCaskReplacements(for: filter).filter { keys.contains($0.key) },
            handoffs: handoffs, unresolved: unresolved,
            paths: caskIconPaths.filter { tokens.contains($0.key) },
            downloads: caskDownloads.filter { tokens.contains($0.key) },
            profiles: caskProfiles.filter { tokens.contains($0.key) },
            protection: caskProtection.filter { tokens.contains($0.key) }, resolved: caskProtectionResolved.intersection(tokens),
            installations: installationChecks, checkedAt: lastCheck, reports: sourceReports
        )
    }

    func makeReview(for filter: UpdateFilter, retry: RunRetry? = nil) -> UpdateReview? {
        guard reviewAvailable, reservedReviewID == nil else { return nil }
        let review = snapshot(filter: filter, id: UUID(), retry: retry)
        if let retry, review.keys != retry.keys || retry.finishedAt != runReport?.finishedAt { return nil }
        guard review.keys.count == review.targets.count else { return nil }
        pendingReview = review
        return review
    }

    func matchesReview(_ review: UpdateReview, filter: UpdateFilter) -> Bool {
        pendingReview == review && reservedReviewID == nil && reviewAvailable
            && filter == review.filter && snapshot(filter: filter, id: review.id, retry: review.retry) == review
    }

    func removing(_ key: String, from review: UpdateReview, filter: UpdateFilter) -> UpdateReview? {
        guard review.keys.contains(key), matchesReview(review, filter: filter) else { return nil }
        if let retry = review.retry {
            return makeReview(for: filter, retry: RunRetry(finishedAt: retry.finishedAt, keys: retry.keys.subtracting([key])))
        }
        selected.remove(key)
        return makeReview(for: filter)
    }

    func reserveReview(_ review: UpdateReview, filter: UpdateFilter) -> Bool {
        guard !review.targets.isEmpty, matchesReview(review, filter: filter) else { return false }
        pendingReview = nil
        reservedReviewID = review.id
        return true
    }

    func canExecuteReview(_ review: UpdateReview) -> Bool {
        reservedReviewID == review.id && reviewAvailable && !review.targets.isEmpty
            && snapshot(filter: review.filter, id: review.id, retry: review.retry) == review
    }
}
