import Foundation

/// Evidence for the selected installation. No source gains ownership or installation rights here.
package struct InstallationEvidence: Sendable {
    package enum Confidence: Sendable {
        case unknown, limited, strong
    }

    package enum Conflict: Sendable {
        case status, versions
    }

    package let confidence: Confidence
    package let conflict: Conflict?

    package init(app: ApplicationInfo, check: InstallationCheck?, status: InstallationCheckStatus) {
        guard let check, status != .stale, check.bundleIdentifier == app.bundleIdentifier,
              InstallationIdentity(path: check.path) == app.installation,
              check.version == app.version, check.buildVersion == app.buildVersion else {
            conflict = nil
            confidence = .unknown
            return
        }
        let answers = check.sources.filter { $0.outcome == .current || $0.outcome == .outdated }
        conflict = Self.disagreement(in: answers)
        let hasIdentity = app.bundleIdentifier?.isEmpty == false || check.caskToken?.isEmpty == false
        let missingTarget = answers.contains { $0.outcome == .outdated && $0.availableVersion?.isEmpty != false }
        let unverifiedCask = check.unconfirmedCaskToken != nil
            || (app.isManagedByBrew && (check.caskToken == nil || check.caskToken != app.caskToken))
        let weakMatch = app.caskMatchProvenance.map { CaskMatchScorer.score(provenance: $0) != .high } ?? false
        if answers.isEmpty {
            confidence = .unknown
        } else if !hasIdentity || missingTarget || unverifiedCask || weakMatch || conflict != nil || answers.count != check.sources.count {
            confidence = .limited
        } else {
            confidence = .strong
        }
    }

    private static func disagreement(in answers: [InstallationSourceCheck]) -> Conflict? {
        let offers = answers.filter { $0.outcome == .outdated }
        for current in answers where current.outcome == .current {
            if offers.contains(where: { $0.source != current.source }) { return .status }
        }
        for (index, offer) in offers.enumerated() {
            guard let version = offer.availableVersion, !version.isEmpty else { continue }
            for other in offers.dropFirst(index + 1) where other.source != offer.source {
                guard let target = other.availableVersion, !target.isEmpty, target != version else { continue }
                switch compareVersions(version, target, scheme: .numericBuild) {
                case .orderedAscending, .orderedDescending, .unknown: return .versions
                case .orderedSame: continue
                }
            }
        }
        return nil
    }
}
